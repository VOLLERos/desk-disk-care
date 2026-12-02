import AppKit

// A background test application visible to NSWorkspace only while the GUI test needs it.
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let testPID = getppid()
Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
    if getppid() != testPID { app.terminate(nil) }
}
app.run()
