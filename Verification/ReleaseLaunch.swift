import AppKit

// Launch the built bundle through Finder's Launch Services entry point.
// Only terminate a process created by this check.
@main @MainActor
struct ReleaseLaunch {
    static func main() async {
        do { try await verify() }
        catch {
            fputs("Release launch check failed: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    static func verify() async throws {
        let url = URL(fileURLWithPath: CommandLine.arguments[1]).standardizedFileURL
        guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { throw CocoaError(.fileReadCorruptFile) }
        let previous = NSRunningApplication.runningApplications(withBundleIdentifier: id)
        guard previous.isEmpty else {
            print("Skipped launch check: the app is already running.")
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        config.arguments = ["-Frostline.hasShownPanel", "YES"]
        let defaults = UserDefaults(suiteName: id)
        let originalFirstRunFlag = defaults?.object(forKey: "Frostline.hasShownPanel")
        defer { defaults?.set(originalFirstRunFlag, forKey: "Frostline.hasShownPanel") }
        let app = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
        defer { if !app.isTerminated { app.terminate() } }
        try await Task.sleep(nanoseconds: 2_000_000_000)
        guard !app.isTerminated, app.activationPolicy == .accessory else { throw CocoaError(.executableLoad) }
        let pid = app.processIdentifier
        func overlays() -> Int {
            let rows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                  kCGNullWindowID) as? [[String: Any]] ?? []
            return rows.filter {
                $0[kCGWindowOwnerPID as String] as? Int32 == pid &&
                $0[kCGWindowLayer as String] as? Int == NSWindow.Level.floating.rawValue
            }.count
        }
        var prefs = defaults.map { SnowPreferences.load(from: $0) } ?? SnowPreferences()
        _ = prefs.advance(to: Date())
        let expected = prefs.effectiveSettings.enabled ? NSScreen.screens.count : 0
        guard overlays() == expected else { throw CocoaError(.validationMissingMandatoryProperty) }
        let reopened = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
        guard reopened.processIdentifier == pid else { throw CocoaError(.executableLoad) }
        print("PASS: Release app launched as a menu bar app, \(overlays()) overlays, reopen reused PID")
        guard app.terminate() else { throw CocoaError(.userCancelled) }
        for _ in 0..<50 {
            if app.isTerminated { break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        guard app.isTerminated, overlays() == 0 else { throw CocoaError(.executableLoad) }
        print("PASS: Release app quit and removed its overlays")
    }
}
