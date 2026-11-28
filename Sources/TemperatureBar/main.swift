import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let prefs = Preferences()
    private var controller: StatusBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = StatusBarController(prefs: prefs)
        controller.start()
        self.controller = controller
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
