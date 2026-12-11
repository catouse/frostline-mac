import AppKit
import Metal
import QuartzCore

// Runs an optimized copy of the production desktop on the active GUI session.
// The only other windows created belong to the disposable fixture child process.
@main @MainActor
struct DesktopProbe {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        Task { @MainActor in
            do {
                try await verify()
                exit(0)
            } catch {
                fputs("FAIL: \(error.localizedDescription)\n", stderr)
                exit(1)
            }
        }
        app.run()
    }

    static func require(_ predicate: Bool, _ message: String) throws {
        if !predicate { throw NSError(domain: "Frostline.Probe", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
    }

    static func wait(_ seconds: Double) async throws {
        try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }

    static func processSeconds() -> Double {
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
             + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
    }

    static func measure(_ name: String, desktop: SnowDesktop, budget: Double) async throws {
        var cpu: [Double] = [], gpu: [Double] = [], particles: [Int] = []
        let gpuStart = desktop.totalGPUTimeMS
        let processStart = processSeconds()
        let start = CACurrentMediaTime()
        desktop.onFrame = { host, device, flakes in
            cpu.append(host)
            gpu.append(device)
            particles.append(flakes)
        }
        try await wait(4)
        desktop.onFrame = nil
        let elapsed = CACurrentMediaTime() - start
        try require(cpu.count >= 60, "\(name): too few presentations (\(cpu.count))")
        let p95 = Int(Double(cpu.count - 1) * 0.95)
        let cpu95 = cpu.sorted()[p95], gpu95 = gpu.sorted()[p95]
        let process = 100 * (processSeconds() - processStart) / elapsed
        let gpuBusy = (desktop.totalGPUTimeMS - gpuStart) / (10 * elapsed)
        let size = desktop.drawableSizes.map { "\(Int($0.width))×\(Int($0.height))" }.joined(separator: "+")
        print(String(format: "%@ | %@ | %d–%d particles | %.1f presentations/s | CPU frame p95 %.2f ms | GPU p95 %.2f ms | process CPU %.1f%% | GPU active %.1f%%",
                     name, size, particles.min()!, particles.max()!, Double(cpu.count) / elapsed,
                     cpu95, gpu95, process, gpuBusy))
        fflush(stdout)
        try require(cpu95 < budget && gpu95 < budget, "\(name): frame budget exceeded")
        let limit = NSScreen.screens.reduce(0) { $0 + min($1.maximumFramesPerSecond, budget < 20 ? 60 : 30) }
        try require(Double(cpu.count) / elapsed <= Double(limit) + 1, "\(name): exceeded frame rate cap")
    }

    static func verify() async throws {
        guard CommandLine.arguments.count == 2, let device = MTLCreateSystemDefaultDevice(),
              !NSScreen.screens.isEmpty else { throw CocoaError(.featureUnsupported) }
        for screen in NSScreen.screens {
            print("\(device.name) | \(screen.localizedName) | \(screen.frame.size) pt | \(screen.backingScaleFactor)× | \(screen.maximumFramesPerSecond) Hz")
        }
        let child = Process(), input = Pipe(), output = Pipe()
        child.executableURL = URL(fileURLWithPath: CommandLine.arguments[1])
        child.standardInput = input
        child.standardOutput = output
        try child.run()
        func command(_ name: String) { try? input.fileHandleForWriting.write(contentsOf: Data((name + "\n").utf8)) }
        defer { command("quit"); try? input.fileHandleForWriting.close() }
        let line = String(decoding: output.fileHandleForReading.availableData, as: UTF8.self)
        let fields = line.split(whereSeparator: \.isWhitespace).compactMap { Int($0) }
        try require(fields.count == 4, "Window fixture did not report geometry")
        let front = UInt32(fields[0]), back = UInt32(fields[1])
        let point = CGPoint(x: fields[2], y: fields[3])
        let desktop = try SnowDesktop(device: device, seed: 147)
        desktop.start()
        defer { desktop.stop() }
        var settings = SnowSettings()
        settings.quality = .balanced
        settings.idleBoost = false
        desktop.setSettings(settings)
        try await wait(4)
        let ids = desktop.observedWindows.map(\.id)
        try require(ids.contains(front) && ids.contains(back) && ids.firstIndex(of: front)! < ids.firstIndex(of: back)!,
                    "Window snapshots must contain both fixture windows in z-order")
        let hit = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
        try require(hit == Int(front), "Hit testing did not pass through the floating overlay to the front fixture")
        try await measure("Balanced / snowfall", desktop: desktop, budget: 16.7)
        command("mini")
        try await wait(1.2)
        try require(!desktop.observedWindows.contains { $0.id == front }, "Minimized window still in snapshot")
        let behind = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
        try require(behind == Int(back), "Hit testing did not reach the exposed rear window")
        command("restore")
        try await wait(1.2)
        try require(desktop.observedWindows.contains { $0.id == front }, "Restored window missing")
        print("PASS: two real windows, z-order, click-through, minimize and restore")
        settings.quality = .battery
        desktop.setSettings(settings)
        try await wait(2)
        try await measure("Battery / snowfall", desktop: desktop, budget: 33.3)
        desktop.perform(.blizzard)
        try await wait(9)
        try await measure("Battery / blizzard", desktop: desktop, budget: 33.3)
        settings.quality = .balanced
        desktop.setSettings(settings)
        try await wait(1)
        try await measure("Balanced / blizzard", desktop: desktop, budget: 16.7)
        let snowy = desktop.displayedDrifts.filter { !$0.isGround && ($0.heights.max() ?? 0) > 1 }
        try require(!snowy.isEmpty, "No visible window-top snow in blizzard")
        if NSScreen.screens.count > 1 {
            func snowOnFixture(_ window: SnowWindow) -> Float {
                desktop.displayedDrifts.first {
                    !$0.isGround && $0.x == window.rect.x && $0.y == window.rect.y
                }?.heights.reduce(0, +) ?? 0
            }
            // The fixture can have a thin layer if another window shelters its roof.
            // Stop adding snow so new deposits can't mask a lost drift after the move.
            settings.accumulation = 0
            settings.cursorSweep = false
            desktop.setSettings(settings)
            let fixtures = desktop.observedWindows.filter { $0.id == back || $0.id == front }
            let old = fixtures.max { snowOnFixture($0) < snowOnFixture($1) }
            let before = old.map(snowOnFixture) ?? 0
            try require(before > 0, "Fixtures have no snow to move")
            command(old?.id == front ? "cross" : "cross-back")
            try await wait(0.7)
            let moved = desktop.observedWindows.first { $0.id == old?.id }
            try require(moved != nil && moved?.rect != old?.rect, "Window did not move between screens")
            try require((moved.map(snowOnFixture) ?? 0) >= before * 0.95, "Moving to the second display lost the window's snow")
            print("PASS: snowy window moved between physical displays with its drift intact")
        }
        settings.enabled = false
        desktop.setSettings(settings)
        try await wait(2.6)
        let frames = desktop.submittedFrames, reads = desktop.windowReads
        try await wait(2)
        try require(frames == desktop.submittedFrames && reads == desktop.windowReads,
                    "Paused app continued drawing or polling")
        print("PASS: paused for 2 s with zero new frames and zero new window reads")
        settings.enabled = true
        settings.snowfall = 0
        desktop.setSettings(settings)
        try await wait(1)
        let cleared = desktop.submittedFrames
        try require(cleared - frames == desktop.drawableSizes.count, "Expected one clear per screen")
        try await wait(2)
        try require(desktop.submittedFrames == cleared, "Empty desktop kept submitting frames")
        settings.snowfall = 0.42
        desktop.setSettings(settings)
        try await wait(1)
        try require(desktop.submittedFrames > cleared, "Snowfall did not resume on the empty desktop")
        print("PASS: empty desktop cleared each screen once and resumed drawing when snow returned")
    }
}
