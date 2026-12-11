import AppKit
import MetalKit
import QuartzCore

@MainActor
final class SnowDesktop {
    private let engine: SnowEngine
    private let device: MTLDevice
    private let renderer: SnowRenderer
    private let windowQueue = DispatchQueue(label: "Frostline.window-geometry", qos: .userInitiated)
    private var overlays: [ScreenOverlay] = []
    private var windows: [SnowWindow] = []
    private var screenConfiguration: [ScreenConfiguration] = []
    private var settings = SnowSettings()
    private var frame = SnowFrame()
    private var lastStep = 0.0
    private var lastReport = 0.0
    private var lastWindowRequest = -Double.infinity
    private var pollingGeneration = 0
    private var pendingPoll = false
    private var running = false
    private var suspended = false
    private var primaryTop: CGFloat = 0
    private var fastestFPS = 60
    private var idleSeconds = 0.0
    private var lastIdleCheck = -Double.infinity
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []

    var onStats: ((Int, Float) -> Void)?
    #if FROSTLINE_PROBE
    var onFrame: ((_ cpuMS: Double, _ gpuMS: Double, _ particles: Int) -> Void)?
    private(set) var submittedFrames = 0
    private(set) var windowReads = 0
    var totalGPUTimeMS: Double { renderer.totalGPUTimeMS }
    var observedWindows: [SnowWindow] { windows }
    var displayedDrifts: [SnowDrift] { frame.drifts }
    var drawableSizes: [CGSize] { overlays.map { $0.view.drawableSize } }
    #endif

    init(device: MTLDevice, seed: UInt64 = UInt64.random(in: 1 ... .max)) throws {
        self.device = device
        renderer = try SnowRenderer(device: device)
        engine = SnowEngine(seed: seed)
    }

    func start() {
        rebuildDisplays()
        observe(.default, NSApplication.didChangeScreenParametersNotification) { $0.rebuildDisplays() }
        let workspace = NSWorkspace.shared.notificationCenter
        observe(workspace, NSWorkspace.activeSpaceDidChangeNotification) { $0.refreshSpace() }
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            observe(workspace, name) { $0.suspend() }
        }
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            observe(workspace, name) { $0.resume() }
        }
    }

    private func observe(_ center: NotificationCenter, _ name: Notification.Name,
                         action: @escaping (SnowDesktop) -> Void) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            if let self { action(self) }
        }
        observers.append((center, token))
    }

    func setSettings(_ value: SnowSettings) {
        let previous = settings
        settings = value
        if value.quality != previous.quality { overlays.forEach { $0.setQuality(value.quality) } }
        if previous.plowIntervalMinutes != nil && value.plowIntervalMinutes == nil {
            engine.cancelPendingPlow()
        }
        if !value.enabled && previous.enabled { engine.clear() }
        if !suspended { setRunning(value.enabled || engine.hasContent) }
    }

    func perform(_ action: SnowAction) {
        switch action {
        case .clear: engine.clear()
        case .plow: engine.plow()
        case .scheduledPlow: engine.scheduledPlow(settings: settings)
        case .blizzard: engine.blizzard()
        }
        if !suspended { setRunning(settings.enabled || engine.hasContent) }
    }

    func stop() {
        for (center, token) in observers { center.removeObserver(token) }
        observers.removeAll()
        setRunning(false)
        overlays.forEach { $0.close() }
        overlays.removeAll()
    }

    private struct ScreenConfiguration: Equatable {
        var display: SnowDisplay
        var scale: CGFloat
        var refreshRate: Int
    }

    private func menuBarFrames() -> [CGRect] {
        let rows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        let level = Int(CGWindowLevelForKey(.mainMenuWindow))
        return rows.compactMap { row in
            guard row[kCGWindowLayer as String] as? Int == level,
                  row[kCGWindowOwnerName as String] as? String == "Window Server",
                  let bounds = row[kCGWindowBounds as String] as? [String: Any] else { return nil }
            return CGRect(dictionaryRepresentation: bounds as CFDictionary)
        }
    }

    private func rebuildDisplays() {
        let screens = NSScreen.screens
        primaryTop = screens.first?.frame.maxY ?? 0
        // A secondary screen can report no visible-frame inset even with a menu bar.
        // Read the actual bars once for the whole display configuration.
        let bars = menuBarFrames()
        let configurations = screens.map { screen in
            let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
            let rect = DesktopCoordinates.quartzRect(screen.frame, primaryTop: primaryTop)
            let bounds = CGDisplayBounds(id)
            let bar = bars.first { bar in
                abs(bar.minX - bounds.minX) <= 1 && abs(bar.width - bounds.width) <= 1 &&
                bar.minY <= bounds.minY + 1 && bar.maxY >= bounds.minY - 1 && bar.height > 0
            }
            let previous = screenConfiguration.first { $0.display.id == id && $0.display.rect == rect }
            let fallback = max(screen.frame.maxY - screen.visibleFrame.maxY, screen.safeAreaInsets.top,
                               NSStatusBar.system.thickness)
            let height = bar.map { Float($0.height) } ?? previous?.display.menuBarHeight ?? Float(fallback)
            return ScreenConfiguration(display: SnowDisplay(id: id, rect: rect, menuBarHeight: height),
                                       scale: screen.backingScaleFactor, refreshRate: screen.maximumFramesPerSecond)
        }
        guard configurations != screenConfiguration else { return }
        screenConfiguration = configurations
        fastestFPS = max(1, configurations.map(\.refreshRate).max() ?? 60)
        overlays.forEach { $0.close() }
        overlays = zip(screens, configurations).map { screen, config in
            let overlay = ScreenOverlay(screen: screen, display: config.display, device: device, renderer: renderer)
            overlay.setQuality(settings.quality)
            overlay.onFrame = { [weak self] in self?.draw($0) }
            overlay.run(running)
            return overlay
        }
        updateWorld()
        lastWindowRequest = -.infinity
    }

    private func refreshSpace() {
        pollingGeneration &+= 1
        lastWindowRequest = -.infinity
        windows = []
        updateWorld()
    }

    private func updateWorld() {
        engine.updateWorld(displays: screenConfiguration.map(\.display), windows: windows)
    }

    private func suspend() {
        suspended = true
        setRunning(false)
    }

    private func resume() {
        suspended = false
        rebuildDisplays()
        setRunning(settings.enabled || engine.hasContent)
    }

    private func setRunning(_ value: Bool) {
        guard running != value else { return }
        running = value
        lastStep = 0
        lastWindowRequest = -.infinity
        pollingGeneration &+= 1
        overlays.forEach { $0.run(value) }
        if !value { onStats?(0, 0) }
    }

    private func requestWindows(at now: Double) {
        // A drag needs fresh bounds. A stationary desktop only needs eight queries per second.
        let interval = NSEvent.pressedMouseButtons & 1 != 0 ? 1.0 / 40 : 0.125
        guard !pendingPoll, now - lastWindowRequest >= interval else { return }
        pendingPoll = true
        lastWindowRequest = now
        #if FROSTLINE_PROBE
        windowReads += 1
        #endif
        let generation = pollingGeneration
        windowQueue.async { [weak self] in
            let next = WindowList.read()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.pendingPoll = false
                guard self.running, self.pollingGeneration == generation, next != self.windows else { return }
                self.windows = next
                self.updateWorld()
            }
        }
    }

    private func draw(_ overlay: ScreenOverlay) {
        guard running else { return }
        let now = CACurrentMediaTime()
        let fps = min(fastestFPS, settings.quality == .high ? fastestFPS : settings.quality == .balanced ? 60 : 30)
        // Displays can tick together. Advance the shared simulation once for coincident callbacks.
        if lastStep == 0 || now - lastStep >= 0.5 / Double(fps) {
            let dt = lastStep == 0 ? 1 / Double(fps) : min(0.1, now - lastStep)
            lastStep = now
            requestWindows(at: now)
            if now - lastIdleCheck >= 1, let anyEvent = CGEventType(rawValue: UInt32.max) {
                idleSeconds = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyEvent)
                lastIdleCheck = now
            }
            let cursor = settings.cursorSweep ? DesktopCoordinates.quartzPoint(NSEvent.mouseLocation, primaryTop: primaryTop) : nil
            frame.drifts.removeAll(keepingCapacity: true)
            engine.step(dt: Float(dt), settings: settings, cursor: cursor, idleSeconds: idleSeconds)
            if !settings.enabled && !engine.hasContent {
                frame = SnowFrame()
                setRunning(false)
                return
            }
            engine.makeFrame(into: &frame)
            if now - lastReport >= 1 {
                lastReport = now
                onStats?(engine.particleCount, engine.snowDepth)
            }
        }
        let submitted = renderer.draw(frame: frame, viewport: overlay.display.rect, in: overlay.view)
        #if FROSTLINE_PROBE
        if submitted {
            submittedFrames += 1
            onFrame?((CACurrentMediaTime() - now) * 1000, renderer.recentGPUTimeMS, engine.particleCount)
        }
        #else
        _ = submitted
        #endif
    }
}
