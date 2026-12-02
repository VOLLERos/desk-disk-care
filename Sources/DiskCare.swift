import AppKit
import SwiftUI

@MainActor final class Delegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!, item: NSStatusItem!, clock: Timer?, desk: Desk!
    func applicationDidFinishLaunching(_ n: Notification) {
        var home = fm.homeDirectoryForCurrentUser.canonical
        let a = CommandLine.arguments
        if a.count == 3 && a[1] == "--fixture" {
            let fixture = URL(fileURLWithPath:a[2]).canonical
            guard fixture.deletingLastPathComponent().lastPathComponent == "runs",
                  fixture.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent == "tests",
                  fm.fileExists(atPath:fixture.appendingPathComponent(".diskcare-fixture").path) else {
                fputs("测试目录无效，请使用 tests/fixture.py 创建样本。\n", stderr)
                NSApp.terminate(nil); return
            }
            home=fixture
        }
        desk = Desk(home:home)
        window = NSWindow(contentRect:NSRect(x:0,y:0,width:1200,height:720),styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
        window.title = "磁盘管家"; window.titlebarAppearsTransparent=true; window.titleVisibility = .hidden
        window.isReleasedWhenClosed=false; window.minSize=NSSize(width:940,height:620)
        let host = NSHostingView(rootView:Panel(m:desk).ignoresSafeArea())
        host.sizingOptions = []
        window.contentView=host
        window.center()
        let top = NSMenu(); let appMenu = NSMenu()
        let section = NSMenuItem(); section.submenu=appMenu; top.addItem(section)
        appMenu.addItem(withTitle:"打开磁盘管家",action:#selector(openPanel),keyEquivalent:"0").target=self
        appMenu.addItem(withTitle:"关闭窗口",action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w")
        appMenu.addItem(withTitle:"退出磁盘管家",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        NSApp.mainMenu=top
        item=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        item.button?.image=NSImage(systemSymbolName:"internaldrive",accessibilityDescription:"磁盘可用容量")
        item.button?.imagePosition = .imageLeading
        refresh()
        clock = Timer.scheduledTimer(withTimeInterval:30,repeats:true){[weak self] _ in Task { @MainActor in self?.refresh() } }
        openPanel()
    }
    func refresh() {
        let d = VolumeReading.read()
        item.button?.title = d.map { " " + diskSize($0.free) } ?? " —"
        let menu = NSMenu()
        menu.addItem(withTitle:d.map{"可用 " + diskSize($0.free) + " / " + diskSize($0.total)} ?? "容量不可读",action:nil,keyEquivalent:"")
        menu.addItem(withTitle:"打开磁盘管家",action:#selector(openPanel),keyEquivalent:"").target=self
        menu.addItem(withTitle:"恢复记录",action:#selector(openHistory),keyEquivalent:"").target=self
        menu.addItem(withTitle:"退出",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        item.menu=menu
    }
    @objc func openPanel() { window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps:true) }
    @objc func openHistory() { desk.show(.recovery); openPanel() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool { openPanel(); return true }
}
@main struct DiskCare {
    @MainActor static func main() {
        let a = NSApplication.shared
        let d = Delegate(); a.delegate=d; a.setActivationPolicy(.regular)
        withExtendedLifetime(d) { a.run() }
    }
}
