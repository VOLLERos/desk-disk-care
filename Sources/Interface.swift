import SwiftUI
import Charts

extension Page {
    var tint: Color {
        switch self {
        case .junk: return Color(red:0.28,green:0.84,blue:0.38)
        case .apps: return Color(red:0.22,green:0.64,blue:1)
        case .files,.duplicates: return Color(red:0.16,green:0.82,blue:0.81)
        case .overview: return Color(red:0.90,green:0.25,blue:0.88)
        default: return Color(red:0.61,green:0.39,blue:1)
        }
    }
    var intro: (String,[String]) {
        switch self {
        case .overview: return ("快速查看这台 Mac 上可复查的空间。", ["扫描用户缓存","查看日志占用","逐项预览并恢复"])
        case .junk: return ("先看看哪些文件占了空间，再选择要清理的项目。",["用户缓存","用户日志","语言资源"])
        case .apps: return ("查看已安装的应用、版本和专属数据。",["应用程序卸载","应用专属文件","疑似卸载残留"])
        case .files: return ("在选定目录中找出大型文件和久未修改的文件。",["100 MiB 及以上","180 天未修改","查看实际占用"])
        case .duplicates: return ("按内容查重，每组保留一份原件。",["先比较文件长度","核对 SHA-256","保留原件"])
        case .lens: return ("直观地查看目录占用，逐层找到大文件夹。",["存储空间分布图","包含隐藏文件","逐层查看目录"])
        case .login: return ("查看登录时打开的应用和已安装的后台配置。",["登录时打开","用户与全机代理","系统后台服务"])
        case .recovery: return ("将废纸篓中的项目放回原位置。",[])
        }
    }
}
@MainActor final class Desk: ObservableObject {
    @Published var page = Page.overview
    @Published var folder: URL
    @Published var report: Report?
    @Published var busy = false
    @Published var writing = false
    @Published var selection = Set<String>()
    @Published var filter = ""
    @Published var kind = "全部"
    @Published var message = ""
    @Published var receipts: [HistoryItem] = []
    private var task: Task<Void,Never>?, generation = UUID()
    let scanner: Scanner, recovery: Recovery
    init(home: URL) {
        scanner = Scanner(home:home)
        let d = home.appendingPathComponent("Downloads")
        folder = d
        recovery = Recovery(directory:home.appendingPathComponent("Library/Application Support/磁盘管家/恢复记录"))
    }
    var visible: [Entry] {
        (report?.rows ?? []).filter { (kind == "全部" || $0.kind == kind) && (filter.isEmpty || ($0.id + $0.note).localizedCaseInsensitiveContains(filter)) }
    }
    func stop() {
        generation = UUID(); task?.cancel(); task = nil; busy = false
    }
    func show(_ next: Page) {
        guard !writing else { return }
        stop(); report = nil; selection = []; filter = ""; kind = "全部"; message = ""; page = next
        if next == .recovery { readReceipts() }
    }
    func readReceipts() {
        do { receipts = try recovery.history() }
        catch { message = error.localizedDescription }
    }
    func choose() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true; p.canChooseFiles = false; p.directoryURL = folder; p.prompt = "选择目录"
        if p.runModal() == .OK, let u = p.url { show(page); folder = u.canonical }
    }
    func scan(clearMessage: Bool = true) {
        stop(); selection = []; filter = ""; kind = "全部"; busy = true; report = nil
        if clearMessage { message = "" }
        let id = generation, page = page, dir = folder, scanner = scanner
        let work = Task.detached(priority:.userInitiated) { try await scanner.scan(page, folder:dir) }
        task = Task {
            do {
                let result = try await withTaskCancellationHandler(operation: { try await work.value }, onCancel:{ work.cancel() })
                guard id == generation else { return }
                report = result
            } catch { if id == generation && !Task.isCancelled { message = error.localizedDescription } }
            if id == generation { busy = false }
        }
    }
    var personalReminder: String? {
        let folders = Set(selection.compactMap { scanner.personalFolder(for: URL(fileURLWithPath: $0)) }).sorted()
        guard !folders.isEmpty else { return nil }
        return "已选项目来自「" + folders.joined(separator: "」「") + "」，请确认这些个人文件已不再需要。"
    }
    func move() {
        let chosen = (report?.rows ?? []).filter { selection.contains($0.id) && $0.eligible }
        guard !chosen.isEmpty, !writing else { return }
        writing = true
        Task {
            let (n, errors) = await recovery.move(chosen)
            writing = false
            message = (["已移入废纸篓 \(n) 项。"] + errors.prefix(2)).joined(separator: "\n")
            scan(clearMessage:false)
        }
    }
}
struct Emblem: View {
    let page: Page
    var body: some View {
        let color = page.tint
        ZStack {
            RoundedRectangle(cornerRadius:page == .junk ? 140 : 70)
                .fill(LinearGradient(colors:[.white.opacity(0.72),color,color.opacity(0.42),.black.opacity(0.68)],startPoint:.topLeading,endPoint:.bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius:page == .junk ? 140 : 70).stroke(.white.opacity(0.43),lineWidth:2))
                .rotation3DEffect(.degrees(16), axis:(1,0.15,0))
                .shadow(color:color.opacity(0.38),radius:34,y:12)
            Image(systemName:page.icon).font(.system(size:94,weight:.semibold)).symbolRenderingMode(.hierarchical)
                .foregroundStyle(.linearGradient(colors:[.white,color.opacity(0.95)],startPoint:.top,endPoint:.bottom))
                .shadow(color:.black.opacity(0.55),radius:5,y:8)
        }.aspectRatio(1.05,contentMode:.fit).frame(maxWidth:285)
    }
}
struct Panel: View {
    @ObservedObject var m: Desk
    @State private var confirm = false
    var page: Page { m.page }
    var body: some View {
        ZStack {
            Color.black
            RadialGradient(colors:[page.tint.opacity(0.6),page.tint.opacity(0.13)],center:UnitPoint(x:0.40,y:0.84),startRadius:12,endRadius:640)
            LinearGradient(colors:[page.tint.opacity(0.12),page.tint.opacity(0.32),page.tint.opacity(0.16)],startPoint:.topLeading,endPoint:.bottomTrailing)
            HStack(spacing:0) {
                VStack(alignment:.leading,spacing:9) {
                    ForEach(Page.allCases.filter{$0 != .recovery},id:\.self) { p in nav(p) }
                    Spacer()
                    nav(.recovery)
                }.padding(.horizontal,16).padding(.top,56).padding(.bottom,28).frame(width:248)
                Rectangle().fill(.white.opacity(0.09)).frame(width:1)
                Group {
                    if page == .recovery { history }
                    else if m.busy { VStack(spacing:18) { ProgressView(); Text("正在扫描" + page.rawValue + "…").font(.title2); Button("取消扫描") { m.stop() } } }
                    else if let r = m.report { results(r) }
                    else { landing }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
            }.disabled(m.writing)
        }.foregroundStyle(.white).preferredColorScheme(.dark)
        .overlay(alignment:.topTrailing) {
            if !m.message.isEmpty { HStack { Text(m.message).textSelection(.enabled); Button { m.message = "" } label:{Image(systemName:"xmark")} }.padding(10).background(.regularMaterial,in:RoundedRectangle(cornerRadius:10)).padding(12) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if page == .recovery { m.readReceipts() }
        }
        .onChange(of:m.filter) { m.selection.removeAll() }
        .onChange(of:m.kind) { m.selection.removeAll() }
        .alert("将所选 \(m.selection.count) 项移到废纸篓？", isPresented:$confirm) {
            Button("取消",role:.cancel) {}
            Button("移到废纸篓",role:.destructive) { m.move() }
        } message:{Text([m.personalReminder, "清空废纸篓前，可以在「恢复记录」中放回。"].compactMap { $0 }.joined(separator: "\n"))}
    }
    func nav(_ p: Page) -> some View {
        Button { m.show(p) } label:{
            HStack(spacing:18) { Image(systemName:p.icon).font(.system(size:16)).frame(width:24).foregroundStyle(p == page ? page.tint : .white.opacity(0.7)); Text(p.rawValue).fontWeight(.semibold); Spacer() }
                .padding(.horizontal,18).frame(height:48).background(.white.opacity(p == page ? 0.15 : 0),in:RoundedRectangle(cornerRadius:14))
        }.buttonStyle(.plain).accessibilityLabel(p.rawValue).accessibilityIdentifier("nav-" + p.rawValue)
    }
    var landing: some View {
        VStack {
            Spacer()
            HStack(spacing:48) {
                Emblem(page:page)
                VStack(alignment:.leading,spacing:14) {
                    Text(page == .apps ? "应用管理" : page.rawValue).font(.system(size:41,weight:.regular))
                    Text(page.intro.0).font(.system(size:17)).foregroundStyle(.white.opacity(0.74)).fixedSize(horizontal:false,vertical:true)
                    VStack(alignment:.leading,spacing:18) {
                        ForEach(Array(page.intro.1.enumerated()),id:\.offset) { i, t in
                            Label(t,systemImage:["circle.grid.2x2.fill","doc.text.magnifyingglass","checkmark.circle.fill"][i]).foregroundStyle(.white.opacity(0.93))
                        }
                    }.padding(.vertical,14)
                    if page.scoped { Button { m.choose() } label:{ Label(m.folder.lastPathComponent + "  ⌄", systemImage:"folder.fill") }.help(m.folder.path) }
                }.frame(maxWidth:350,alignment:.leading)
            }.padding(.horizontal,26)
            Spacer()
            Button { m.scan() } label:{ Text("扫描").font(.system(size:18,weight:.bold)).frame(width:88,height:88)
                    .background(.linearGradient(colors:[page.tint,page.tint.opacity(0.28)],startPoint:.top,endPoint:.bottom),in:Circle()).overlay(Circle().stroke(.white.opacity(0.75),lineWidth:2)).shadow(color:page.tint.opacity(0.52),radius:16) }
                .buttonStyle(.plain).accessibilityIdentifier("start-scan").keyboardShortcut(.defaultAction).padding(.bottom,17)
        }
    }
    func results(_ r: Report) -> some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(page.rawValue).font(.largeTitle); Spacer()
                if page.scoped { Button("更换目录") { m.choose() } }
                Button("重新扫描") { m.scan() }
            }
            if page.scoped { Text(m.folder.path).lineLimit(1).truncationMode(.middle).textSelection(.enabled) }
            Text([r.summary,"\(r.rows.count) 项",r.skipped == 0 ? "" : "跳过 \(r.skipped) 项"].filter{!$0.isEmpty}.joined(separator:"  ·  ")).foregroundStyle(.secondary)
            if page == .lens && !r.rows.isEmpty { lens(r) }
            HStack {
                TextField("搜索路径或应用标识",text:$m.filter).textFieldStyle(.roundedBorder)
                Picker("分类",selection:$m.kind) { ForEach(["全部"] + Set(r.rows.map(\.kind)).sorted(),id:\.self){ Text($0) } }.frame(maxWidth:190)
            }
            if m.visible.isEmpty { Spacer(); Text("没有符合条件的项目").frame(maxWidth:.infinity); Spacer() }
            else {
                ScrollView { LazyVStack(spacing:0) {
                    ForEach(m.visible) { item in row(item); Divider() }
                } }
            }
            if let reminder = m.personalReminder {
                Label(reminder, systemImage: "folder").foregroundStyle(.yellow)
            }
            Divider()
            HStack {
                if page == .login {
                    Button("系统登录项设置") { NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.LoginItems-Settings.extension")!) }
                } else {
                    Text("已选 \(m.selection.count) 项 · " + diskSize(r.rows.filter{m.selection.contains($0.id)}.reduce(0){$0+$1.bytes})).monospacedDigit()
                    Spacer(); Button("移到废纸篓…") { confirm = true }.accessibilityIdentifier("trash-selection").disabled(m.selection.isEmpty)
                }
            }
        }.padding(26)
    }
    func row(_ e: Entry) -> some View {
        HStack(spacing:12) {
            if e.eligible {
                Toggle("选择 " + e.url.lastPathComponent,isOn:Binding(get:{m.selection.contains(e.id)},set:{ if $0 {m.selection.insert(e.id)} else {m.selection.remove(e.id)} })).labelsHidden().toggleStyle(.checkbox).accessibilityIdentifier("pick-" + e.id)
            } else { Image(systemName:"lock").frame(width:16).foregroundStyle(.secondary) }
            VStack(alignment:.leading,spacing:3) {
                Text(e.url.lastPathComponent).fontWeight(.semibold)
                Text(e.url.path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                Text(e.kind + " · " + e.note).font(.callout).foregroundStyle(e.eligible ? page.tint : .white.opacity(0.88))
            }
            Spacer()
            if page != .login || e.bytes > 0 { Text(diskSize(e.bytes)).monospacedDigit() }
            if page == .lens && e.directory { Button("展开"){m.folder=e.url; m.scan()}.accessibilityIdentifier("expand-" + e.id) }
            Button { NSWorkspace.shared.activateFileViewerSelecting([e.url]) } label:{Image(systemName:"magnifyingglass")}.help("在访达中显示")
        }.padding(.vertical,9)
    }
    func lens(_ r: Report) -> some View {
        let top = Array(r.rows.filter { $0.bytes > 0 }.prefix(5))
        let rest = r.rows.reduce(Int64(0)) { $0 + $1.bytes } - top.reduce(0){$0+$1.bytes}
        let chart = top.map { ($0.url.lastPathComponent, $0.bytes) } + (rest > 0 ? [("其他项目",rest)] : [])
        let colors: [Color] = [.cyan, .purple, .mint, .orange, .pink, .gray]
        return HStack {
            Chart(Array(chart.enumerated()),id:\.offset){ i, item in
                SectorMark(angle:.value("占用",item.1),innerRadius:.ratio(0.57),angularInset:1).foregroundStyle(colors[i])
            }.chartLegend(.hidden).frame(width:140,height:110)
            VStack(alignment:.leading,spacing:4) {
                ForEach(Array(chart.enumerated()),id:\.offset) { index, item in
                    HStack { Circle().fill(colors[index]).frame(width:8,height:8); Text(item.0 + "  ·  " + diskSize(item.1)).font(.caption).lineLimit(1) }
                }
            }
            Spacer()
            Button("上一级"){m.folder=m.folder.deletingLastPathComponent(); m.scan()}.disabled(m.folder.path == "/").accessibilityIdentifier("lens-parent")
        }
    }
    var history: some View {
        VStack(alignment:.leading,spacing:16) {
            Text("恢复记录").font(.largeTitle)
            Text("保留原目录，遇到同名文件会停止恢复。").foregroundStyle(.secondary)
            if m.receipts.isEmpty { ContentUnavailableView("没有待恢复的项目",systemImage:"trash") }
            else { ScrollView { LazyVStack { ForEach(m.receipts) { item in
                let receipt = item.receipt
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(receipt.original.lastPathComponent)
                        Text(receipt.original.path).font(.caption).textSelection(.enabled)
                        Text(item.state.rawValue).font(.caption)
                    }.foregroundStyle(item.state == .available ? Color.primary : Color.secondary)
                    Spacer()
                    Button("放回") {
                        do {
                            try m.recovery.restore(receipt)
                            m.message = "已放回原位置"
                        } catch { m.message = error.localizedDescription }
                        m.readReceipts()
                    }.disabled(item.state != .available).accessibilityIdentifier("restore-" + receipt.original.path)
                }
                Divider()
            } } } }
            Spacer(); Button("刷新记录"){m.readReceipts()}
        }.padding(28).frame(maxWidth:.infinity,alignment:.leading)
    }
}
