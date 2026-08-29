import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_: Notification) {
        NSApp.setActivationPolicy(.accessory)
        _ = ScreenCaptureService.ensurePermission()
        UpdateCheckScheduler.checkIfNeeded()
    }

    /// Fired when a .itup file triggered in Finder.
    func application(_: NSApplication, open urls: [URL]) {
        for url in urls where url.pathExtension.lowercased() == "itup" {
            UploaderFileActions.importFile(at: url, promptConfirmation: true)
        }
    }
}
