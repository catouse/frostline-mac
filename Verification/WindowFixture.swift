import AppKit

/// Two real layer-zero windows for testing another process's transparent snow overlay.
/// stdout: front ID, back ID, global AppKit x and y in the overlap.
/// stdin accepts mini, restore, cross, cross-back (move a fixture to another display), and quit.
@MainActor
private final class Fixture: NSObject, NSApplicationDelegate {
    private var front: NSWindow!
    private var back: NSWindow!

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let screen = NSScreen.main else { NSApp.terminate(nil); return }
        let desktop = screen.visibleFrame
        let size = NSSize(width: min(440, desktop.width * 0.48), height: min(280, desktop.height * 0.44))
        let x = desktop.midX - size.width * 0.67
        let y = desktop.midY - size.height * 0.36
        back = window(named: "Frostline test · back", content: NSRect(origin: NSPoint(x: x, y: y), size: size))
        let offset = NSPoint(x: x + size.width * 0.32, y: y - size.height * 0.29)
        front = window(named: "Frostline test · front", content: NSRect(origin: offset, size: size))
        back.orderFrontRegardless()
        front.makeKeyAndOrderFront(nil)
        front.orderFrontRegardless()

        let overlap = front.frame.intersection(back.frame)
        print("\(front.windowNumber) \(back.windowNumber) \(Int(overlap.midX)) \(Int(overlap.midY))")
        fflush(stdout)
        DispatchQueue.global(qos: .utility).async { [self] in
            while let line = readLine() {
                DispatchQueue.main.async { self.command(line) }
                if line == "quit" { return }
            }
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }

    private func window(named name: String, content: NSRect) -> NSWindow {
        let window = NSWindow(contentRect: content, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = name
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        return window
    }

    private func command(_ line: String) {
        switch line {
        case "mini": front.miniaturize(nil)
        case "restore":
            front.deminiaturize(nil)
            front.makeKeyAndOrderFront(nil)
            front.orderFrontRegardless()
        case "cross", "cross-back":
            let window: NSWindow = line == "cross" ? front : back
            if let next = NSScreen.screens.first(where: { $0 != window.screen }) {
                let area = next.visibleFrame
                window.setFrameOrigin(NSPoint(x: area.midX - window.frame.width / 2,
                                              y: area.midY - window.frame.height / 2))
            }
        case "quit": NSApp.terminate(nil)
        default: break
        }
    }
}

@main
private enum FixtureMain {
    @MainActor static func main() {
        let app = NSApplication.shared
        let fixture = Fixture()
        app.setActivationPolicy(.regular)
        app.delegate = fixture
        withExtendedLifetime(fixture) { app.run() }
    }
}
