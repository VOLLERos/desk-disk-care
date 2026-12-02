import AppKit
import Darwin
import ServiceManagement

let fm = FileManager.default
func diskSize(_ bytes: Int64) -> String {
    if bytes == 0 { return "0 B" }
    return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}
struct DiskError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
struct Stamp: Codable, Equatable {
    let device: Int32, inode: UInt64, type: UInt16, size: Int64, sec: Int, nanos: Int
    init?(_ u: URL) {
        var s = stat()
        guard lstat(u.path, &s) == 0 else { return nil }
        device = s.st_dev; inode = s.st_ino; type = s.st_mode & S_IFMT
        size = s.st_size; sec = s.st_mtimespec.tv_sec; nanos = s.st_mtimespec.tv_nsec
    }
}
extension URL {
    var canonical: URL { standardizedFileURL.resolvingSymlinksInPath() }
    func under(_ parent: URL) -> Bool {
        standardizedFileURL.path.hasPrefix(parent.standardizedFileURL.path + "/")
    }
}
enum Page: String, CaseIterable {
    case overview = "智能呵护", junk = "垃圾清理", apps = "应用程序", files = "整理杂乱", duplicates = "重复文件", lens = "空间透镜", login = "登录与后台", recovery = "恢复记录"
    var icon: String {
        switch self {
        case .overview: return "desktopcomputer"
        case .junk: return "sparkles"
        case .apps: return "app.dashed"
        case .files: return "folder.fill"
        case .duplicates: return "square.on.square"
        case .lens: return "chart.pie.fill"
        case .login: return "bolt.fill"
        case .recovery: return "arrow.uturn.backward.circle"
        }
    }
    var scoped: Bool { [.files,.duplicates,.lens].contains(self) }
}
struct AppOwner {
    let name: String
    var appleCache = false

    static func runningNames() -> Set<String> {
        let names = NSWorkspace.shared.runningApplications.flatMap { app in
            [app.bundleIdentifier, app.localizedName, app.bundleURL?.deletingPathExtension().lastPathComponent]
                .compactMap { $0?.lowercased() }
        }
        return Set(names)
    }

    func lockReason(running: Set<String>) -> String? {
        if running.contains(name.lowercased()) {
            return appleCache ? "应用正在运行 · Apple 系统组件缓存，仅供查看" : "应用正在运行，退出后请重新扫描"
        }
        if appleCache { return "Apple 系统组件缓存，仅供查看" }
        return nil
    }
}

struct Entry: Identifiable {
    let url: URL, bytes: Int64, kind: String, note: String, eligible: Bool
    let owner: AppOwner?
    let stamp: Stamp?, duplicate: DuplicateGroup?, directory: Bool
    var id: String { url.path }
    init(_ url: URL, _ bytes: Int64, _ kind: String, _ note: String, _ eligible: Bool = false, group: DuplicateGroup? = nil, home: URL, owner: AppOwner? = nil, running: Set<String> = []) {
        self.url = url.standardizedFileURL
        self.bytes = bytes; self.kind = kind; self.owner = owner
        let ownerReason = owner?.lockReason(running: running)
        let managed = eligible && ProviderPaths.isProviderOwned(url.path, homeDirectory: home)
        let reason = ownerReason ?? (managed ? "云同步管理的目录，仅供查看" : nil)
        self.note = [note, reason].compactMap { $0 }.joined(separator: " · ")
        self.stamp = Stamp(url); self.directory = stamp?.type == S_IFDIR
        self.eligible = eligible && reason == nil && stamp != nil && url.canonical.path == url.standardizedFileURL.path
        self.duplicate = group
    }
}
struct Report {
    var rows: [Entry] = []
    var skipped = 0
    var summary = ""
}
struct Scanner {
    let home: URL
    var real: Bool { home.path == fm.homeDirectoryForCurrentUser.canonical.path }
    var appDirs: [URL] {
        let local = home.appendingPathComponent("Applications")
        return real ? [URL(fileURLWithPath: "/Applications"), local] : [local]
    }
    func scan(_ page: Page, folder: URL) async throws -> Report {
        var r = Report()
        switch page {
        case .junk, .overview:
            let running = AppOwner.runningNames()
            for (sub, label) in [("Caches","用户缓存"),("Logs","用户日志")] {
                let parent = home.appendingPathComponent("Library/" + sub)
                guard fm.fileExists(atPath: parent.path) else { continue }
                let usage = try await StorageExplorer().scan(at: parent)
                r.skipped += usage.inaccessibleCount + usage.skippedCount
                r.rows += usage.entries.map { item in
                    let name = item.url.lastPathComponent
                    let owner = AppOwner(name: name, appleCache: sub == "Caches" && name.lowercased().hasPrefix("com.apple."))
                    let note = item.isPartial ? "部分内容已跳过，仅供查看" : (sub == "Caches" ? "可重新生成的缓存" : "请保留仍需排查问题的日志")
                    return Entry(item.url, item.allocatedSize, label, note, !item.isPartial, home: home, owner: owner, running: running)
                }
            }
            if page == .junk {
                let scanner = LanguageFilesScanner()
                for l in scanner.flatten(scanner.scan(applicationDirs: appDirs.map(\.path))) {
                    r.rows.append(Entry(URL(fileURLWithPath: l.path), l.size, "语言资源", "应用内资源 · 保留签名，仅查看", home: home))
                }
            }
        case .files:
            guard folder.canonical.path == folder.path else { throw DiskError("请选择实际目录。") }
            guard let walk = fm.enumerator(at: folder, includingPropertiesForKeys: [.isPackageKey], options: [.skipsPackageDescendants], errorHandler: { _,_ in r.skipped += 1; return true }) else { throw DiskError("无法打开目录。") }
            let oldest = Date().addingTimeInterval(-180*86400)
            for case let u as URL in walk {
                try Task.checkCancellation()
                var s = stat()
                guard lstat(u.path, &s) == 0 else { r.skipped += 1; continue }
                guard s.st_flags & UInt32(SF_DATALESS) == 0, !u.lastPathComponent.hasSuffix(".icloud"), s.st_mode & S_IFMT != S_IFLNK else {
                    if s.st_mode & S_IFMT == S_IFDIR { walk.skipDescendants() }
                    r.skipped += 1; continue
                }
                guard s.st_mode & S_IFMT == S_IFREG else { continue }
                let old = Double(s.st_mtimespec.tv_sec) < oldest.timeIntervalSince1970
                let big = s.st_size >= 100*1024*1024
                if old || big {
                    let label = big && old ? "大型旧文件" : (big ? "大型文件" : "旧文件")
                    r.rows.append(Entry(u, Int64(s.st_blocks)*512, label, "文件长度 " + diskSize(s.st_size) + (s.st_nlink > 1 ? " · 硬链接，仅查看" : " · 需自行判断"), s.st_nlink == 1 && reviewable(u), home: home))
                }
            }
        case .duplicates:
            let result = try await DuplicateFinder().scan(folder: folder)
            r.skipped = result.skippedFiles.count
            for (index, g) in result.groups.enumerated() {
                for f in g.files {
                    var s = stat()
                    guard lstat(f.url.path, &s) == 0 else { continue }
                    let keep = f.id == g.keeper.id
                    r.rows.append(Entry(f.url, Int64(s.st_blocks)*512, "重复组 \(index+1)", keep ? "保留原件 · SHA-256 相同" : "与 " + g.keeper.url.lastPathComponent + " 内容相同", !keep && s.st_nlink == 1 && reviewable(f.url), group: g, home: home))
                }
            }
            r.summary = "\(result.groups.count) 组内容相同"
        case .lens:
            let usage = try await StorageExplorer().scan(at: folder)
            r.rows = usage.entries.map { item in
                let kind = item.isDirectory ? "文件夹" : (item.isPackage ? "应用或文稿包" : "文件")
                var note = item.isDirectory ? "查看下一级占用" : "磁盘已分配空间"
                if item.isPartial {
                    var reasons: [String] = []
                    if item.inaccessibleCount > 0 { reasons.append("无法读取 " + String(item.inaccessibleCount) + " 项") }
                    if item.skippedCount > 0 { reasons.append("已跳过 " + String(item.skippedCount) + " 项（如链接或云占位文件）") }
                    note = reasons.joined(separator: "，") + (item.isDirectory ? "，仅可展开查看" : "，仅供查看")
                }
                return Entry(item.url, item.allocatedSize, kind, note, !item.isPackage && !item.isPartial && reviewable(item.url), home: home)
            }
            r.skipped = usage.inaccessibleCount + usage.skippedCount
            r.summary = "本层合计 " + diskSize(usage.totalAllocatedSize)
        case .apps:
            r = try applications()
        case .login:
            r = try loginItems()
        case .recovery:
            break
        }
        if page != .duplicates { r.rows.sort { $0.bytes == $1.bytes ? $0.id < $1.id : $0.bytes > $1.bytes } }
        return r
    }
    // Generic file searches must never offer to move a managed database or part of an app bundle.
    func reviewable(_ u: URL) -> Bool {
        guard u.under(home), !u.under(home.appendingPathComponent("Library")), !u.under(home.appendingPathComponent("Applications")) else { return false }
        var st = stat()
        guard lstat(u.path, &st) == 0 else { return false }
        if st.st_mode & S_IFMT == S_IFDIR {
            guard u.deletingLastPathComponent().path != home.path else { return false }
        } else if st.st_nlink != 1 { return false }
        return !u.pathComponents.contains { $0.hasPrefix(".") || $0.hasSuffix(".app") || $0.hasSuffix(".photoslibrary") }
    }
    func personalFolder(for url: URL) -> String? {
        for (path, label) in [("Documents", "文稿"), ("Desktop", "桌面"), ("Pictures", "图片"), ("Movies", "影片"), ("Music", "音乐")] {
            if url.under(home.appendingPathComponent(path)) { return label }
        }
        return nil
    }

    func applications() throws -> Report {
        let running = AppOwner.runningNames()
        var report = Report(), apps: [String: [URL]] = [:]
        for dir in appDirs where fm.fileExists(atPath: dir.path) {
            for item in try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: []) {
                try Task.checkCancellation()
                let bundles = item.pathExtension == "app" ? [item] : ((try? fm.contentsOfDirectory(at: item, includingPropertiesForKeys: [])) ?? []).filter { $0.pathExtension == "app" }
                for app in bundles where app.path == app.canonical.path {
                    guard let b = Bundle(url: app), let id = b.bundleIdentifier else { continue }
                    apps[id, default: []].append(app)
                    let own = app.path == Bundle.main.bundlePath
                    let ver = b.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "未知"
                    report.rows.append(Entry(app, FileSizeCalculator.directorySize(of: app, includeHidden: true), "应用程序", "\(id) · v\(ver)", !own, home: home, owner: AppOwner(name: id), running: running))
                }
            }
        }
        for (sub, suffix) in [("Caches",""), ("Logs",""), ("Application Support",""), ("Preferences",".plist")] {
            let base = home.appendingPathComponent("Library/" + sub)
            for item in (try? fm.contentsOfDirectory(at: base, includingPropertiesForKeys: [])) ?? [] {
                let name = item.lastPathComponent
                guard suffix.isEmpty || name.hasSuffix(suffix) else { continue }
                let id = String(name.dropLast(suffix.count))
                guard id.contains("."), !id.hasPrefix("com.apple."), id.range(of: #"^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+){2,}$"#, options:.regularExpression) != nil else { continue }
                let known = apps[id]
                let only = known?.count == 1
                let cacheOrLog = sub == "Caches" || sub == "Logs"
                let allow = only || (known == nil && cacheOrLog)
                let detail = only ? " · " + known![0].lastPathComponent : (allow ? " · 安装目录未匹配，确认用途后选择" : " · 归属待确认，仅查看")
                report.rows.append(Entry(item, FileSizeCalculator.size(of: item) ?? 0, only ? "应用专属文件" : "疑似残留", id + detail, allow, home: home, owner: AppOwner(name: id), running: running))
            }
        }
        return report
    }
    func loginItems() throws -> Report {
        var r = Report()
        var roots = [(home.appendingPathComponent("Library/LaunchAgents"), "用户代理")]
        if real {
            for (path, label) in [("/Library/LaunchAgents","全机代理"),("/Library/LaunchDaemons","全机守护进程"),("/System/Library/LaunchAgents","系统代理"),("/System/Library/LaunchDaemons","系统守护进程")] { roots.append((URL(fileURLWithPath:path), label)) }
        }
        for (dir, label) in roots {
            for u in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [])) ?? [] where u.pathExtension == "plist" {
                try Task.checkCancellation()
                let id = NSDictionary(contentsOf: u)?["Label"] as? String ?? u.lastPathComponent
                var state = "配置文件，只读"
                if real && !dir.path.hasPrefix("/System/") {
                    switch SMAppService.statusForLegacyPlist(at:u) {
                    case .enabled: state = "已允许"
                    case .requiresApproval: state = "需系统批准"
                    case .notRegistered: state = "未注册"
                    default: state = "系统未报告状态"
                    }
                }
                r.rows.append(Entry(u, FileSizeCalculator.size(of: u) ?? 0, label, id + " · " + state, home: home))
            }
        }
        if real { r.rows += registeredItems() }
        r.summary = "登录及后台配置 · 只读"
        return r
    }
}

struct VolumeReading {
    let free: Int64, total: Int64
    static func read() -> Self? {
        var s = statfs()
        guard statfs(fm.homeDirectoryForCurrentUser.path, &s) == 0 else { return nil }
        return Self(free:Int64(s.f_bavail)*Int64(s.f_bsize),total:Int64(s.f_blocks)*Int64(s.f_bsize))
    }
}
