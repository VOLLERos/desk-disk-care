import AppKit
import ApplicationServices

func attr<T>(_ e:AXUIElement, _ key:String) -> T? {
    var value:CFTypeRef?
    guard AXUIElementCopyAttributeValue(e,key as CFString,&value) == .success else {return nil}
    return value as? T
}
func search(_ e:AXUIElement, depth:Int=0, matching:(AXUIElement)->Bool) -> AXUIElement? {
    if matching(e) {return e}
    guard depth<16 else{return nil}
    for child in (attr(e,"AXChildren") as [AXUIElement]? ?? []) {
        if let found=search(child,depth:depth+1,matching:matching) {return found}
    }
    return nil
}
func wait(_ label:String, _ test:()->Bool) {
    for _ in 0..<100 { if test() {return}; RunLoop.current.run(until: Date().addingTimeInterval(0.1)) }
    fputs("UI check failed: "+label+"\n",stderr); exit(1)
}
let args = CommandLine.arguments
let root=URL(fileURLWithPath:args[1]).standardizedFileURL
precondition(root.deletingLastPathComponent().lastPathComponent == "runs")
let fm=FileManager.default
let cache=root.appendingPathComponent("Library/Caches/org.example.harborsample")
let dataURL=cache.appendingPathComponent("index.cache")
let data=try Data(contentsOf:dataURL)
let bundleID = ProcessInfo.processInfo.environment["BUNDLE_ID"] ?? "dev.desk.disk-care"
let apps=NSRunningApplication.runningApplications(withBundleIdentifier:bundleID)
precondition(apps.count==1)
let ax=AXUIElementCreateApplication(apps[0].processIdentifier)
if let extras = attr(ax,"AXExtrasMenuBar") as AXUIElement?,
   let items = attr(extras,"AXChildren") as [AXUIElement]? {
    let values = items.flatMap { item in ["AXTitle","AXDescription","AXValue"].compactMap { attr(item,$0) as String? } }
    print("Menu extra: " + values.joined(separator:" | "))
}
func element(_ id: String) -> AXUIElement? {
    search(ax, matching: { (attr($0, "AXIdentifier") as String?) == id })
}
func containsText(_ text: String) -> Bool {
    search(ax, matching: { (attr($0, "AXValue") as String?)?.contains(text) == true }) != nil
}
func press(_ id:String) {
    wait(id) {
        guard let e=search(ax,matching:{(attr($0,"AXIdentifier") as String?)==id}) else {return false}
        return AXUIElementPerformAction(e,kAXPressAction as CFString) == .success
    }
    Thread.sleep(forTimeInterval:0.22)
}
func capture(_ n:String) throws {
    guard args.count>2 else{return}
    if ProcessInfo.processInfo.environment["CAPTURE_UI"] == "fix" && !n.hasPrefix("返工") { return }
    let p=Process()
    p.executableURL=URL(fileURLWithPath:args[2]);p.arguments=[bundleID,"tests/ui/替代-"+n+".png"]
    try p.run();p.waitUntilExit();precondition(p.terminationStatus==0)
}
func closeMoveSheet(buttonTitle: String = "移到废纸篓", reminder: String? = nil) {
    press("trash-selection")
    var confirm: AXUIElement?
    wait("native confirmation") {
        guard let sheet=search(ax,matching:{(attr($0,"AXRole") as String?)=="AXSheet"}) else{return false}
        if let reminder, search(sheet, matching: { (attr($0, "AXValue") as String?)?.contains(reminder) == true }) == nil {
            return false
        }
        confirm=search(sheet,matching:{ e in
            guard (attr(e,"AXRole") as String?)=="AXButton" else{return false}
            return ["AXTitle","AXDescription","AXValue"].contains { (attr(e,$0) as String?)==buttonTitle }
        })
        return confirm != nil
    }
    // SwiftUI's native destructive sheet can reject AXPress. Click the verified button's accessibility bounds.
    var position: CFTypeRef?, size: CFTypeRef?
    guard AXUIElementCopyAttributeValue(confirm!,"AXPosition" as CFString,&position) == .success,
          AXUIElementCopyAttributeValue(confirm!,"AXSize" as CFString,&size) == .success else { exit(1) }
    var origin=CGPoint.zero, extent=CGSize.zero
    guard AXValueGetValue(position as! AXValue,.cgPoint,&origin), AXValueGetValue(size as! AXValue,.cgSize,&extent) else { exit(1) }
    let point=CGPoint(x:origin.x+extent.width/2,y:origin.y+extent.height/2)
    for type in [CGEventType.leftMouseDown,.leftMouseUp] {
        CGEvent(mouseEventSource:nil,mouseType:type,mouseCursorPosition:point,mouseButton:.left)?.post(tap:.cghidEventTap)
    }
}
for page in ["智能呵护","应用程序","整理杂乱","空间透镜"] {
    press("nav-"+page);try capture(page)
}
press("start-scan")
wait("lens result") { search(ax,matching:{(attr($0,"AXValue") as String?)?.contains("本层合计") == true}) != nil }
wait("partial directory reason") { containsText("已跳过") && containsText("仅可展开查看") }
try capture("空间分布"); try capture("返工-目录锁定原因")
press("lens-parent")
press("expand-" + root.appendingPathComponent("Documents").path)
let document = root.appendingPathComponent("Documents/航线草稿.txt")
press("pick-" + document.path)
wait("personal file selection reminder") { containsText("已选项目来自「文稿」") }
try capture("返工-文稿提醒")
closeMoveSheet(buttonTitle: "取消", reminder: "已选项目来自「文稿」")
wait("document confirmation cancelled") { search(ax,matching:{(attr($0,"AXRole") as String?)=="AXSheet"}) == nil }
precondition(fm.fileExists(atPath: document.path))
print("PASS GUI: partial folder shows a reason and selecting a document shows the personal-file reminder.")
press("nav-垃圾清理");try capture("垃圾清理")
press("start-scan")
press("pick-"+cache.path)
try capture("清理预览")
// Start the app after selecting its cache, so the second check must stop this move.
let helper = Process()
helper.executableURL = root.appendingPathComponent("Applications/HarborSample.app/Contents/MacOS/HarborSample")
try helper.run()
wait("sample application registered") {
    NSWorkspace.shared.runningApplications.contains { $0.processIdentifier == helper.processIdentifier && $0.bundleIdentifier == "org.example.harborsample" }
}
closeMoveSheet()
wait("newly running application blocked") { containsText("已移入废纸篓 0 项") && containsText("应用正在运行") }
let namedLog = root.appendingPathComponent("Library/Logs/HarborSample")
let appleCache = root.appendingPathComponent("Library/Caches/com.apple.DiskCareSample")
wait("protected rows after rescan") {
    containsText(cache.path) && containsText(namedLog.path) && containsText(appleCache.path)
        && element("pick-" + cache.path) == nil && element("pick-" + namedLog.path) == nil
        && element("pick-" + appleCache.path) == nil && containsText("系统组件缓存")
}
precondition(try! Data(contentsOf: dataURL) == data)
try capture("返工-运行中保护")
press("nav-智能呵护"); press("start-scan")
wait("overview honors both matches") {
    containsText(cache.path) && containsText(namedLog.path) && containsText("应用正在运行")
        && element("pick-" + cache.path) == nil && element("pick-" + namedLog.path) == nil
}
helper.terminate(); helper.waitUntilExit()
wait("sample application quit") {
    !NSWorkspace.shared.runningApplications.contains { $0.processIdentifier == helper.processIdentifier }
}
print("PASS GUI: launch after selection blocked the move; bundle-ID cache, named log and Apple cache locked in preview.")
press("nav-垃圾清理"); press("start-scan"); press("pick-" + cache.path)
closeMoveSheet()
wait("source moved") { !fm.fileExists(atPath:cache.path) }
press("nav-恢复记录")
wait("read-only history reasons") { containsText("废纸篓中已不存在") && containsText("原位置已不存在") }
for path in ["Documents/旧航线.txt", "旧项目/速记.txt"] {
    guard let button = element("restore-" + root.appendingPathComponent(path).path),
          (attr(button, "AXEnabled") as Bool?) == false else { fatalError("inactive restore button expected") }
}
try capture("恢复记录"); try capture("返工-恢复状态")
print("PASS GUI: both unavailable receipts remain visible, with a reason and disabled restore button.")
press("restore-"+cache.path)
wait("restored bytes") { (try? Data(contentsOf:dataURL))==data }
print("PASS GUI: previewed one generated cache, selected its exact path, confirmed Trash, read history, restored identical 131072 bytes.")
