import AppKit
import SwiftUI
import ServiceManagement

extension SnoozeDuration {
    var titleKey: String {
        switch self {
        case .quarterHour: return "15 minutes"
        case .hour: return "1 hour"
        case .tomorrow: return "Until tomorrow at 8:00"
        }
    }
}

@MainActor
final class SnowControls: NSObject, ObservableObject {
    @Published private(set) var language = AppLanguage.load()
    @Published private(set) var preferences: SnowPreferences
    @Published private(set) var particles = 0
    @Published private(set) var depth = 0
    @Published private(set) var loginNeedsApproval = false
    @Published private(set) var loginError: String?

    private let onSettings: (SnowSettings) -> Void
    private let onAction: (SnowAction) -> Void
    private let defaults = UserDefaults.standard
    private let popover = NSPopover()
    private var statusItem: NSStatusItem?
    private var timer: Timer?
    private var deadline: Date?
    private var lastSent: SnowSettings?
    private var latestStats = (particles: 0, depth: 0)

    init(onSettings: @escaping (SnowSettings) -> Void, onAction: @escaping (SnowAction) -> Void) {
        self.onSettings = onSettings
        self.onAction = onAction
        self.preferences = SnowPreferences.load(from: .standard)
        super.init()
    }

    func start() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem = item
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "snowflake", accessibilityDescription: "Frostline")
            button.image?.isTemplate = true
            button.toolTip = "Frostline"
            button.target = self
            button.action = #selector(statusClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: SnowPanel(controls: self))
        NotificationCenter.default.addObserver(self, selector: #selector(syncClock),
                                               name: .NSSystemClockDidChange, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(syncClock),
                                                          name: NSWorkspace.didWakeNotification, object: nil)
        refreshLogin()
        reconcile()
        if !defaults.bool(forKey: "Frostline.hasShownPanel") {
            // AppKit attaches the status item to the menu bar after launch.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self, !self.defaults.bool(forKey: "Frostline.hasShownPanel") else { return }
                self.showPanel()
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        deadline = nil
        lastSent = nil
        NotificationCenter.default.removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        popover.close()
        popover.contentViewController = nil
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        statusItem = nil
    }

    func showPanel() {
        guard let button = statusItem?.button else { return }
        refreshLogin()
        reconcile()
        publishStats()
        if !popover.isShown, let contentView = popover.contentViewController?.view {
            // AppKit positions the popover using contentSize before SwiftUI lays out the window.
            popover.contentSize = contentView.fittingSize
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
        if popover.isShown { defaults.set(true, forKey: "Frostline.hasShownPanel") }
    }

    func updateStats(particles: Int, depth: Float) {
        latestStats = (particles, Int(depth.rounded()))
        if popover.isShown { publishStats() }
    }

    func setLanguage(_ selection: AppLanguage) {
        guard selection != language else { return }
        selection.save(to: defaults)
        language = selection
    }

    func text(_ key: String) -> String {
        language.text(key)
    }

    private func publishStats() {
        if particles != latestStats.particles { particles = latestStats.particles }
        if depth != latestStats.depth { depth = latestStats.depth }
    }

    func binding<Value>(_ path: WritableKeyPath<SnowSettings, Value>) -> Binding<Value> {
        Binding(
            get: { self.preferences.settings[keyPath: path] },
            set: { newValue in self.reconcile { prefs, _ in prefs.settings[keyPath: path] = newValue } }
        )
    }

    func setEnabled(_ enabled: Bool) {
        reconcile { prefs, _ in
            prefs.settings.enabled = enabled
            prefs.snoozedUntil = nil
        }
    }

    func setInterval(_ minutes: Int?) {
        reconcile { prefs, now in prefs.setInterval(minutes, now: now) }
    }

    func snooze(_ duration: SnoozeDuration) {
        reconcile { prefs, now in prefs.snooze(duration, now: now) }
    }

    func resume() {
        reconcile { prefs, _ in prefs.snoozedUntil = nil }
    }

    func perform(_ action: SnowAction) {
        switch action {
        case .blizzard:
            guard preferences.settings.enabled else { return }
            resume()
        case .plow:
            guard preferences.settings.enabled else { return }
            reconcile { prefs, now in
                prefs.snoozedUntil = nil
                prefs.resetPlowDeadline(now: now)
            }
        case .clear, .scheduledPlow: break
        }
        onAction(action)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        loginError = nil
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch {
            loginError = error.localizedDescription
        }
        refreshLogin()
    }

    func openLoginSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    private func refreshLogin() {
        let status = SMAppService.mainApp.status
        let awaiting = status == .requiresApproval
        if loginNeedsApproval != awaiting { loginNeedsApproval = awaiting }
        let registered = status == .enabled || awaiting
        if preferences.settings.launchAtLogin != registered {
            reconcile { prefs, _ in prefs.settings.launchAtLogin = registered }
        }
    }

    @objc private func syncClock() {
        reconcile()
    }

    private func reconcile(_ edit: ((inout SnowPreferences, Date) -> Void)? = nil) {
        let now = Date()
        var updated = preferences
        edit?(&updated, now)
        let dispatchPlow = updated.advance(to: now)
        if updated != preferences {
            preferences = updated
            updated.save(to: defaults)
        }
        let effective = updated.effectiveSettings
        if effective != lastSent {
            lastSent = effective
            onSettings(effective)
        }
        if dispatchPlow { onAction(.scheduledPlow) }
        let next = updated.nextEvent
        guard next != deadline || timer?.isValid == false else { return }
        timer?.invalidate()
        timer = nil
        deadline = next
        if let next {
            let timer = Timer(fireAt: next, interval: 0, target: self,
                              selector: #selector(syncClock), userInfo: nil, repeats: false)
            timer.tolerance = 0.25
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }
    }

    @objc private func statusClick(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true {
            popover.performClose(nil)
            reconcile()
            let menu = makeMenu()
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.minY - 4), in: sender)
        } else if popover.isShown {
            popover.performClose(sender)
        } else {
            showPanel()
        }
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func item(_ title: String, _ action: Selector, in parent: NSMenu) -> NSMenuItem {
            let result = parent.addItem(withTitle: title, action: action, keyEquivalent: "")
            result.target = self
            return result
        }
        _ = item(text("Open Frostline…"), #selector(openFromMenu), in: menu)
        menu.addItem(.separator())
        item(text("Start blizzard"), #selector(blizzardFromMenu), in: menu).isEnabled = preferences.settings.enabled
        item(text("Send the plow"), #selector(plowFromMenu), in: menu).isEnabled = preferences.settings.enabled
        _ = item(text("Clear snow"), #selector(clearFromMenu), in: menu)
        menu.addItem(.separator())
        if preferences.snoozedUntil != nil {
            _ = item(text("Resume snowfall"), #selector(resumeFromMenu), in: menu)
        } else {
            let submenu = NSMenu()
            for (index, duration) in SnoozeDuration.allCases.enumerated() {
                item(text(duration.titleKey), #selector(snoozeFromMenu(_:)), in: submenu).tag = index
            }
            let snooze = menu.addItem(withTitle: text("Snooze"), action: nil, keyEquivalent: "")
            snooze.submenu = submenu
            snooze.isEnabled = preferences.settings.enabled
        }
        item(text("Snowfall"), #selector(toggleFromMenu), in: menu).state = preferences.settings.enabled ? .on : .off
        menu.addItem(.separator())
        _ = item(text("Quit Frostline"), #selector(quit), in: menu)
        return menu
    }

    @objc private func openFromMenu() { showPanel() }
    @objc private func blizzardFromMenu() { perform(.blizzard) }
    @objc private func plowFromMenu() { perform(.plow) }
    @objc private func clearFromMenu() { perform(.clear) }
    @objc private func resumeFromMenu() { resume() }
    @objc private func toggleFromMenu() { setEnabled(!preferences.settings.enabled) }
    @objc private func snoozeFromMenu(_ sender: NSMenuItem) { snooze(SnoozeDuration.allCases[sender.tag]) }
    @objc func quit() { NSApp.terminate(nil) }
}
