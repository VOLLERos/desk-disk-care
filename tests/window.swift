import Cocoa
import ScreenCaptureKit
@main struct Capture {
    static func main() async throws {
        _ = NSApplication.shared
        let args = CommandLine.arguments
        let windows = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true).windows
        guard let w = windows.filter({ $0.owningApplication?.bundleIdentifier == args[1] && $0.frame.width > 600 && (args.count < 4 || $0.title == args[3]) }).max(by: { $0.frame.width < $1.frame.width }) else { throw CocoaError(.fileNoSuchFile) }
        print(w.frame)
        let config = SCStreamConfiguration()
        config.width = Int(w.frame.width); config.height = Int(w.frame.height)
        config.ignoreShadowsSingleWindow = true; config.showsCursor = false
        let img = try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: w), configuration: config)
        try NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
    }
}
