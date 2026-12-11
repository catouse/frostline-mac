import AppKit
import Metal

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var desktop: SnowDesktop?
    private var controls: SnowControls?

    func applicationDidFinishLaunching(_ notification: Notification) {
        do {
            guard let device = MTLCreateSystemDefaultDevice() else {
                throw NSError(domain: "Frostline", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: AppLanguage.load().text("Metal is unavailable on this Mac.")
                ])
            }
            let desktop = try SnowDesktop(device: device)
            self.desktop = desktop
            let controls = SnowControls(onSettings: { [weak desktop] in desktop?.setSettings($0) },
                                        onAction: { [weak desktop] in desktop?.perform($0) })
            self.controls = controls
            desktop.onStats = { [weak controls] in controls?.updateStats(particles: $0, depth: $1) }
            desktop.start()
            controls.start()
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            NSAlert(error: error).runModal()
            NSApp.terminate(nil)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        controls?.showPanel()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        controls?.stop()
        desktop?.stop()
    }
}

let application = NSApplication.shared
let appDelegate = AppDelegate()
application.setActivationPolicy(.accessory)
application.delegate = appDelegate
application.run()
