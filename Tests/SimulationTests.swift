import XCTest
@testable import FrostlineCore

final class SimulationTests: XCTestCase {
    private let screen = SnowDisplay(id: 11, rect: SIMD4(0, 0, 850, 560))
    private let front = SnowWindow(id: 20, rect: SIMD4(130, 160, 550, 240), depth: 0.15)
    private let back = SnowWindow(id: 21, rect: SIMD4(220, 220, 310, 160), depth: 0.48)

    private func world(windows: [SnowWindow], seed: UInt64 = 380) -> SnowEngine {
        let engine = SnowEngine(seed: seed)
        engine.updateWorld(displays: [screen], windows: windows)
        return engine
    }

    private func advance(_ engine: SnowEngine, _ seconds: Double, settings: SnowSettings = SnowSettings()) {
        for _ in 0..<Int((seconds * 30).rounded()) {
            engine.step(dt: 1.0 / 30, settings: settings, cursor: nil, idleSeconds: 0)
        }
    }

    private func frame(_ engine: SnowEngine) -> SnowFrame {
        var result = SnowFrame()
        engine.makeFrame(into: &result)
        return result
    }

    private func roof(_ engine: SnowEngine, _ window: SnowWindow) -> SnowDrift? {
        frame(engine).drifts.first { !$0.isGround && abs($0.depth - window.depth) < 0.0002 }
    }

    func testFallSpeedChangesVerticalTravelOfAirborneFlakes() {
        func flight(speed: Float, melting: Bool) -> (before: [SnowSprite], after: [SnowSprite]) {
            let engine = world(windows: [front])
            var settings = SnowSettings()
            settings.foregroundSnow = true
            settings.foregroundSnowfallRatio = 1
            engine.clear() // Emit from the top so no flake lands during the measurement.
            advance(engine, 0.5, settings: settings)
            let before = frame(engine).sprites
            settings.snowfall = 0
            settings.fallSpeed = speed
            if melting { engine.clear() }
            advance(engine, 0.1, settings: settings)
            return (before, frame(engine).sprites)
        }
        for melting in [false, true] {
            let (before, normal) = flight(speed: 1, melting: melting)
            XCTAssertTrue(before.contains { $0.depth > 0.9 })
            XCTAssertTrue(before.contains { $0.center.y >= front.rect.y })
            XCTAssertEqual(before.count, normal.count)
            for speed: Float in [0.25, 2] {
                let adjusted = flight(speed: speed, melting: melting).after
                XCTAssertEqual(adjusted.count, before.count)
                for (start, (base, actual)) in zip(before, zip(normal, adjusted)) {
                    XCTAssertEqual(actual.center.x, base.center.x)
                    XCTAssertEqual(actual.center.y - start.center.y,
                                   (base.center.y - start.center.y) * speed, accuracy: 0.0001)
                }
            }
        }
    }

    func testAirborneFlakesReachTheSameLedgeAtEveryFallSpeed() throws {
        // A fast flake can cross both ledges and the next collision row in one long frame.
        let upper = SnowWindow(id: 1, rect: SIMD4(-400, 495, 1650, 60), depth: 0.48)
        let lower = SnowWindow(id: 2, rect: SIMD4(-400, 508, 1650, 60), depth: 0.15)
        func landedSnow(speed: Float) throws -> Float {
            let engine = world(windows: [lower, upper])
            var settings = SnowSettings()
            settings.backgroundSnow = false
            settings.wind = 0
            engine.clear()
            advance(engine, 2, settings: settings)
            settings.snowfall = 0
            settings.fallSpeed = speed
            for _ in 0..<400 {
                engine.step(dt: 0.1, settings: settings, cursor: nil, idleSeconds: 0)
            }
            XCTAssertEqual(engine.particleCount, 0)
            XCTAssertNil(roof(engine, lower))
            return try XCTUnwrap(roof(engine, upper)).heights.reduce(0, +)
        }
        let normal = try landedSnow(speed: 1)
        for speed: Float in [0.25, 2] {
            XCTAssertEqual(try landedSnow(speed: speed), normal, accuracy: 0.001)
        }
    }

    func testAccumulationUsesLocalMenuBarHeightAndActiveSnowfallTime() throws {
        let displays = [
            SnowDisplay(id: 1, rect: SIMD4(0, 0, 800, 220), menuBarHeight: 24),
            SnowDisplay(id: 2, rect: SIMD4(900, 0, 800, 220), menuBarHeight: 38)
        ]
        let ledges = [
            SnowWindow(id: 1, rect: SIMD4(0, 90, 800, 120), depth: 0.15),
            SnowWindow(id: 2, rect: SIMD4(1040, 90, 520, 120), depth: 0.48)
        ]
        let engine = SnowEngine(seed: 42)
        engine.updateWorld(displays: displays, windows: ledges)
        var settings = SnowSettings()
        settings.wind = 0
        func simulate(seconds: Int) {
            for _ in 0..<(seconds * 10) {
                engine.step(dt: 0.1, settings: settings, cursor: nil, idleSeconds: 0)
            }
        }
        func assertDepth(fractionOfMenuBar: Float) throws {
            for (display, ledge) in zip(displays, ledges) {
                let heights = try XCTUnwrap(roof(engine, ledge)).heights
                // Measure the flat center, away from the curved ends where snow spills.
                let center = heights[(heights.count / 4)..<(3 * heights.count / 4)]
                let mean = center.reduce(0, +) / Float(center.count)
                let expected = display.menuBarHeight * fractionOfMenuBar
                XCTAssertEqual(mean, expected, accuracy: expected * 0.10)
            }
        }
        settings.accumulation = 0.01
        simulate(seconds: 600)
        try assertDepth(fractionOfMenuBar: 1.0 / 60)
        engine.clear()
        simulate(seconds: 2)
        settings.accumulation = 0.10
        for halfHour in 1...2 {
            simulate(seconds: 1800)
            try assertDepth(fractionOfMenuBar: Float(halfHour) / 2)
        }
    }

    func testZeroAccumulationLeavesLedgesAndGroundClearDuringSnowAndBlizzard() {
        let engine = world(windows: [front])
        var settings = SnowSettings()
        settings.accumulation = 0
        settings.foregroundSnow = true
        for storm in [false, true] {
            if storm { engine.blizzard() }
            advance(engine, 6, settings: settings)
            XCTAssertGreaterThan(engine.particleCount, 0)
            XCTAssertEqual(engine.snowDepth, 0)
        }
    }

    func testSnowLandsOnExposedWindowAndMinimizedWindowKeepsSnow() throws {
        let engine = world(windows: [front, back])
        advance(engine, 6)
        let first = try XCTUnwrap(roof(engine, front))
        XCTAssertGreaterThan(first.heights.reduce(0,+), 0)
        XCTAssertNil(roof(engine, back))
        engine.updateWorld(displays: [screen], windows: [back])
        XCTAssertNil(roof(engine, front))
        advance(engine, 4)
        XCTAssertNotNil(roof(engine, back))
        engine.updateWorld(displays: [screen], windows: [front, back])
        XCTAssertEqual(roof(engine, front)?.heights, first.heights)
    }

    func testFreshSnowOnUpperLedgeIsNotCopiedDirectlyBelow() {
        let upper = SnowWindow(id: 2, rect: SIMD4(0, 100, 850, 320), depth: 0.48)
        let lower = SnowWindow(id: 1, rect: SIMD4(275, 240, 300, 120), depth: 0.15)
        let engine = world(windows: [lower, upper])
        engine.clear() // Skip initial flakes scattered throughout the screen.
        var settings = SnowSettings()
        settings.snowOnLowerWindows = true
        settings.backgroundSnow = false
        settings.wind = 0
        for _ in 0..<(30 * 8) {
            let nearbyClump = frame(engine).sprites.contains { p in
                p.kind == .clump && p.center.y > lower.rect.y - 30 && p.center.y < lower.rect.y &&
                p.center.x >= lower.rect.x && p.center.x <= lower.rect.x + lower.rect.z
            }
            if nearbyClump { break }
            engine.step(dt: 1.0 / 30, settings: settings, cursor: nil, idleSeconds: 0)
            if roof(engine, lower) != nil {
                XCTFail("The sheltered ledge gained fresh snow before a clump reached it")
                return
            }
        }
        XCTAssertNotNil(roof(engine, upper))
    }

    func testLowerWindowCollectsSnowOnlyAfterUpperClumpFalls() throws {
        try checkFallingClump(movingReceiver: false)
    }

    func testForegroundFlakeReachesExposedLowerLedgeBeforeSnowAccumulates() {
        let upper = SnowWindow(id: 2, rect: SIMD4(-80, 80, 1010, 320), depth: 0.48)
        let lower = SnowWindow(id: 1, rect: SIMD4(200, 245, 450, 200), depth: 0.15)
        let hidden = SnowWindow(id: 3, rect: SIMD4(250, 300, 300, 80), depth: 0.80)
        for enabled in [false, true] {
            let engine = world(windows: [lower, upper, hidden])
            engine.clear() // Start with clear skies so every arriving flake has a flight path.
            var settings = SnowSettings()
            settings.foregroundSnow = enabled
            settings.backgroundSnow = false
            settings.wind = 0
            var previous = frame(engine)
            var landed = false
            for _ in 0..<(30 * 14) {
                engine.step(dt: 1.0 / 30, settings: settings, cursor: nil, idleSeconds: 0)
                let next = frame(engine)
                if !landed && next.drifts.contains(where: { $0.y == lower.rect.y }) {
                    XCTAssertTrue(enabled)
                    XCTAssertTrue(previous.sprites.contains { flake in
                        flake.kind == .flake && flake.depth < upper.depth &&
                        flake.center.x >= lower.rect.x - 3 && flake.center.x <= lower.rect.x + lower.rect.z + 3 &&
                        flake.center.y >= lower.rect.y - 5 && flake.center.y <= lower.rect.y + 12
                    }, "The first deposit needs an airborne flake at the lower rim")
                    landed = true
                }
                previous = next
            }
            XCTAssertEqual(landed, enabled)
            XCTAssertNil(roof(engine, hidden))
            if enabled {
                func flakeOverWindowFace(_ sprite: SnowSprite) -> Bool {
                    sprite.kind == .flake && sprite.center.y > upper.rect.y + 20 &&
                        sprite.center.y < lower.rect.y - 20
                }
                let settled = roof(engine, lower)?.heights.reduce(0, +) ?? 0
                XCTAssertTrue(previous.sprites.contains(where: flakeOverWindowFace))
                settings.foregroundSnow = false
                advance(engine, 1.0 / 30, settings: settings)
                XCTAssertFalse(frame(engine).sprites.contains(where: flakeOverWindowFace))
                XCTAssertEqual(roof(engine, lower)?.heights.reduce(0, +) ?? 0, settled, accuracy: settled * 0.01)
            }
        }
    }

    func testForegroundSnowDensityAndAccumulationFollowIndependentRatios() {
        // Both ledges catch the same screen width. Their rounded ends are outside the display.
        let upper = SnowWindow(id: 2, rect: SIMD4(-80, 100, 1010, 340), depth: 0.48)
        let lower = SnowWindow(id: 1, rect: SIMD4(-80, 260, 1010, 180), depth: 0.15)
        func measure(_ settings: SnowSettings) -> (density: Int, lower: Float, upper: Float) {
            let engine = world(windows: [lower, upper])
            engine.clear()
            advance(engine, 8, settings: settings)
            let receiver = settings.foregroundSnow ? lower : upper
            func mass(on ledge: SnowWindow) -> Float {
                guard let drift = roof(engine, ledge) else { return 0 }
                return drift.heights.reduce(0, +) * drift.spacing
            }
            let initialLower = mass(on: lower), initialUpper = mass(on: upper)
            let band = (receiver.rect.y - 65)..<(receiver.rect.y - 35)
            var flakeSamples = 0
            for _ in 0..<(24 * 6) {
                advance(engine, 1.0 / 6, settings: settings)
                for flake in frame(engine).sprites where flake.kind == .flake && band.contains(flake.center.y) {
                    // The upper window hides the original background layer in the lower band.
                    if !settings.foregroundSnow || flake.depth < upper.depth { flakeSamples += 1 }
                }
            }
            return (flakeSamples, mass(on: lower) - initialLower, mass(on: upper) - initialUpper)
        }
        for background in [false, true] {
            var settings = SnowSettings()
            settings.backgroundSnow = background
            settings.wind = 0
            settings.snowfall = 0.75
            settings.accumulation = 0.05
            let ordinary = measure(settings)
            XCTAssertGreaterThan(ordinary.density, 0)
            XCTAssertGreaterThan(ordinary.upper, 0)
            settings.foregroundSnow = true
            func check(density: Float, accumulation: Float) {
                let foreground = measure(settings)
                let context = "Density \(settings.foregroundSnowfallRatio), accumulation \(settings.foregroundAccumulationRatio), background \(background)"
                // The nonzero rates include sampling variation in flake size and travel time.
                XCTAssertEqual(Float(foreground.density) / Float(ordinary.density), density,
                               accuracy: density == 0 ? 0 : 0.1, context)
                XCTAssertEqual(foreground.lower / ordinary.upper, accumulation,
                               accuracy: accumulation == 0 ? 0 : 0.1, context)
                XCTAssertEqual(foreground.upper / ordinary.upper, 1, accuracy: 0.1, context)
            }
            check(density: 0.5, accumulation: 0.5)
            if !background {
                for (density, accumulation): (Float, Float) in [(0.25, 0.75), (0.75, 0.25), (1, 0), (0, 1)] {
                    settings.foregroundSnowfallRatio = density
                    settings.foregroundAccumulationRatio = accumulation
                    check(density: density, accumulation: density == 0 ? 0 : accumulation)
                }
            }
        }
    }

    func testAirborneForegroundFlakesKeepTheirEmissionWeightAndUseCurrentAccumulation() {
        let upper = SnowWindow(id: 2, rect: SIMD4(-80, 80, 1010, 370), depth: 0.48)
        let lower = SnowWindow(id: 1, rect: SIMD4(-80, 350, 1010, 180), depth: 0.15)
        func landedArea(after adjust: (inout SnowSettings) -> Void) -> Float {
            let engine = world(windows: [lower, upper])
            engine.clear()
            var settings = SnowSettings()
            settings.foregroundSnow = true
            settings.foregroundSnowfallRatio = 0.25
            settings.foregroundAccumulationRatio = 0.75
            settings.backgroundSnow = false
            settings.wind = 0
            advance(engine, 1.5, settings: settings)
            XCTAssertTrue(frame(engine).sprites.contains {
                $0.kind == .flake && $0.center.y > upper.rect.y + 20 && $0.center.y < lower.rect.y
            })
            XCTAssertNil(roof(engine, lower))
            adjust(&settings)
            advance(engine, 7, settings: settings)
            guard let drift = roof(engine, lower) else { return 0 }
            return drift.heights.reduce(0, +) * drift.spacing
        }
        // Stop the weather to measure what the original cohort deposits with its original ratios.
        let reference = landedArea { $0.snowfall = 0 }
        XCTAssertGreaterThan(reference, 0)
        XCTAssertEqual(landedArea { $0.foregroundSnowfallRatio = 0 }, reference, accuracy: 0.01)
        XCTAssertEqual(landedArea { $0.foregroundAccumulationRatio = 0 }, 0)
    }

    func testWindCannotDepositForegroundSnowOnItsOwnRoundedLedge() {
        let display = SnowDisplay(id: 1, rect: SIMD4(0, 0, 1200, 740))
        let lower = SnowWindow(id: 1, rect: SIMD4(110, 360, 980, 225), depth: 0.15)
        let upper = SnowWindow(id: 2, rect: SIMD4(-30, 160, 1260, 490), depth: 0.45)
        let hidden = SnowWindow(id: 3, rect: SIMD4(170, 440, 860, 100), depth: 0.6)
        let engine = SnowEngine(seed: 6102)
        engine.updateWorld(displays: [display], windows: [lower, upper, hidden])
        engine.clear()
        var settings = SnowSettings()
        settings.foregroundSnow = true
        settings.snowfall = 0.8
        settings.accumulation = 0.1
        // Snow from the upper window needs almost two seconds to cover this 200-point gap.
        advance(engine, 1, settings: settings)
        XCTAssertNil(roof(engine, lower))
        advance(engine, 3, settings: settings)
        XCTAssertNotNil(roof(engine, lower))
    }

    func testInitialFlakesAndBlizzardCannotSeedShelteredWindowSnow() {
        let upper = SnowWindow(id: 2, rect: SIMD4(-80, 60, 1010, 300), depth: 0.48)
        let lower = SnowWindow(id: 1, rect: SIMD4(200, 220, 410, 200), depth: 0.15)
        var settings = SnowSettings()
        settings.snowOnLowerWindows = true
        settings.backgroundSnow = false
        settings.wind = 0
        for blizzard in [false, true] {
            let engine = world(windows: [lower, upper])
            if blizzard { engine.blizzard() }
            advance(engine, 0.5, settings: settings)
            XCTAssertGreaterThan(engine.particleCount, 0)
            XCTAssertNil(roof(engine, lower), "Sheltered ledge received snow too soon (blizzard: \(blizzard))")
        }
    }

    func testMovingLowerWindowCanMissAnAlreadyFallingClump() throws {
        try checkFallingClump(movingReceiver: true)
    }

    private func checkFallingClump(movingReceiver: Bool) throws {
        let upper = SnowWindow(id: 2, rect: SIMD4(40, 100, 500, 300), depth: 0.48)
        var lower = SnowWindow(id: 1, rect: SIMD4(170, 240, 250, 210), depth: 0.15)
        let hidden = SnowWindow(id: 3, rect: SIMD4(170, 200, 250, 160), depth: 0.8)
        let originalSpan = lower.rect.x..<(lower.rect.x + lower.rect.z)
        let engine = world(windows: [upper])
        var settings = SnowSettings()
        settings.wind = 0
        settings.snowfall = 0.85
        settings.accumulation = 1
        settings.backgroundSnow = false
        advance(engine, 120, settings: settings)
        settings.snowfall = 0
        advance(engine, 20, settings: settings)
        XCTAssertFalse(frame(engine).sprites.contains { $0.kind == .flake })

        // Only the upper ledge has snow. Its corners are outside the lower ledge's span.
        engine.updateWorld(displays: [screen], windows: [lower, upper, hidden])
        advance(engine, 8, settings: settings)
        XCTAssertNil(roof(engine, lower))
        settings.snowOnLowerWindows = true

        func area(_ scene: SnowFrame, on window: SnowWindow) -> Float {
            guard let drift = scene.drifts.first(where: { !$0.isGround && $0.y == window.rect.y }) else { return 0 }
            return drift.heights.reduce(0, +) * drift.spacing
        }

        var previousUpper = area(frame(engine), on: upper)
        var releasedArea: Float?
        var releaseY: Float?
        var lastAirborneY: Float?
        for _ in 0..<(30 * 60) {
            engine.step(dt: 1.0 / 30, settings: settings, cursor: nil, idleSeconds: 0)
            let scene = frame(engine)
            let currentUpper = area(scene, on: upper)
            let received = area(scene, on: lower)
            XCTAssertEqual(area(scene, on: hidden), 0)
            if received > 0 {
                XCTAssertFalse(movingReceiver, "A moving window should not carry an airborne clump")
                let start = try XCTUnwrap(releaseY)
                let last = try XCTUnwrap(lastAirborneY)
                XCTAssertGreaterThan(last - start, 80)
                XCTAssertLessThan(abs(lower.rect.y - last), 24)
                XCTAssertLessThanOrEqual(received, try XCTUnwrap(releasedArea) + 0.5)
                advance(engine, 1.0 / 30, settings: settings)
                XCTAssertGreaterThan(area(frame(engine), on: lower), 0)
                return
            }
            if let clump = scene.sprites.first(where: { $0.kind == .clump && originalSpan.contains($0.center.x) }) {
                if releaseY == nil {
                    releaseY = clump.center.y
                    releasedArea = previousUpper - currentUpper
                    XCTAssertGreaterThan(try XCTUnwrap(releasedArea), 1)
                    XCTAssertLessThan(clump.center.y, upper.rect.y + 20)
                    settings.snowOnLowerWindows = false // Already airborne snow keeps falling.
                    if movingReceiver {
                        lower.rect.x = 590
                        engine.updateWorld(displays: [screen], windows: [lower, upper, hidden])
                    }
                }
                lastAirborneY = clump.center.y
                if movingReceiver && clump.center.y > lower.rect.y + 20 {
                    advance(engine, 1, settings: settings)
                    XCTAssertNil(roof(engine, lower))
                    return
                }
            }
            previousUpper = currentUpper
        }
        XCTFail("A snowy upper ledge should occasionally shed a clump onto the visible ledge below")
    }

    func testWindowMinimizedWhileMeltingRestoresWithCleanLedge() {
        let engine = world(windows: [front])
        engine.blizzard()
        advance(engine, 2)
        XCTAssertNotNil(roof(engine, front))
        engine.clear()
        engine.updateWorld(displays: [screen], windows: [])
        advance(engine, 2)
        engine.updateWorld(displays: [screen], windows: [front])
        XCTAssertNil(roof(engine, front))
    }

    func testLongStationaryWindowRetainsSnowWhenBrieflyMinimized() throws {
        let engine = world(windows: [front])
        var calm = SnowSettings()
        calm.snowfall = 0
        for _ in 0..<18_010 {
            engine.step(dt: 0.1, settings: calm, cursor: nil, idleSeconds: 0)
        }
        advance(engine, 6)
        let before = try XCTUnwrap(roof(engine, front))
        engine.updateWorld(displays: [screen], windows: [])
        engine.updateWorld(displays: [screen], windows: [front])
        XCTAssertEqual(roof(engine, front)?.heights, before.heights)
    }

    func testSlowDragCarriesSnowAndFlingReleasesClumps() throws {
        let engine = world(windows: [front])
        var snowfall = SnowSettings()
        snowfall.accumulation = 1
        advance(engine, 45, settings: snowfall)
        engine.updateWorld(displays: [screen], windows: [front])
        let original = try XCTUnwrap(roof(engine, front))
        advance(engine, 1.0 / 30)
        var moved = front
        moved.rect.x += 1
        engine.updateWorld(displays: [screen], windows: [moved])
        XCTAssertEqual(roof(engine, moved)?.x, original.x + 1)
        advance(engine, 1.0 / 30)
        let gentle = try XCTUnwrap(roof(engine, moved)).heights.reduce(0,+)
        XCTAssertGreaterThan(gentle, original.heights.reduce(0,+) * 0.95)
        moved.rect.x += 65
        engine.updateWorld(displays: [screen], windows: [moved])
        advance(engine, 1.0 / 30)
        let shaken = try XCTUnwrap(roof(engine, moved)).heights.reduce(0,+)
        XCTAssertLessThan(shaken, gentle * 0.65)
        XCTAssertGreaterThan(frame(engine).sprites.filter { $0.kind == .clump }.count, 8)
    }

    func testCursorBrushesExposedRoof() throws {
        let engine = world(windows: [front])
        engine.blizzard()
        advance(engine, 4)
        var settings = SnowSettings()
        settings.enabled = false
        let previous = try XCTUnwrap(roof(engine, front))
        let center = previous.heights.count / 2
        let lx = Float(center) * previous.spacing
        let y = front.rect.y - 1
        let before = previous.heights[(center-10)...(center+10)].reduce(0,+)
        engine.step(dt: 1.0 / 60, settings: settings, cursor: SIMD2(front.rect.x + lx - 32,y), idleSeconds: 0)
        engine.step(dt: 1.0 / 60, settings: settings, cursor: SIMD2(front.rect.x + lx + 32,y), idleSeconds: 0)
        let after = try XCTUnwrap(roof(engine, front)).heights[(center-10)...(center+10)].reduce(0,+)
        XCTAssertLessThan(after, before * 0.55)
        XCTAssertTrue(frame(engine).sprites.contains { $0.kind == .powder })
    }

    func testPlowMovesRealSnowAndLeavesClearedTrail() throws {
        let engine = world(windows: [front])
        engine.blizzard()
        advance(engine, 5)
        let before = try XCTUnwrap(roof(engine, front))
        var settings = SnowSettings()
        settings.enabled = false
        engine.plow()
        advance(engine, 1.7, settings: settings)
        let snapshot = frame(engine)
        let truck = try XCTUnwrap(snapshot.sprites.first { $0.kind == .plow && $0.depth > 0.1 })
        let after = try XCTUnwrap(roof(engine, front))
        let path = truck.facing > 0 ? 15..<64 : (after.heights.count-64)..<(after.heights.count-15)
        XCTAssertLessThan(after.heights[path].reduce(0,+), before.heights[path].reduce(0,+) * 0.4)
        XCTAssertGreaterThan(after.heights.max() ?? 0, before.heights.max() ?? 0)
        XCTAssertTrue(snapshot.sprites.contains { $0.kind == .exhaust })
    }

    func testBlizzardWaitsSixSecondsThenDispatchesWindowAndGroundPlows() {
        let engine = world(windows: [front])
        engine.blizzard()
        advance(engine, 15)
        XCTAssertGreaterThan(engine.particleCount, 4250)
        XCTAssertGreaterThan(frame(engine).frost, 0.3)
        advance(engine, 6)
        engine.scheduledPlow(settings: SnowSettings())
        advance(engine, 5)
        XCTAssertFalse(frame(engine).sprites.contains { $0.kind == .plow })
        advance(engine, 3)
        let trucks = frame(engine).sprites.filter { $0.kind == .plow }
        XCTAssertEqual(trucks.count, 2)
        XCTAssertGreaterThan(trucks.map(\.size.x).max() ?? 0, (trucks.map(\.size.x).min() ?? 0) * 1.4)
    }

    func testManualOnlyKeepsSnowThroughBlizzardUntilPlowIsRequested() {
        let engine = world(windows: [front])
        var manual = SnowSettings()
        manual.plowIntervalMinutes = nil
        engine.scheduledPlow(settings: manual)
        advance(engine, 1, settings: manual)
        XCTAssertFalse(frame(engine).sprites.contains { $0.kind == .plow })

        engine.blizzard()
        advance(engine, 29, settings: manual)
        XCTAssertFalse(frame(engine).sprites.contains { $0.kind == .plow })
        XCTAssertNotNil(roof(engine, front))

        engine.plow()
        advance(engine, 1, settings: manual)
        XCTAssertEqual(frame(engine).sprites.filter { $0.kind == .plow }.count, 2)
    }

    func testSwitchingToManualCancelsPostBlizzardCountdown() {
        let engine = world(windows: [front])
        engine.blizzard()
        advance(engine, 24)
        var manual = SnowSettings()
        manual.plowIntervalMinutes = nil
        advance(engine, 1, settings: manual)
        advance(engine, 4) // Back to timed mode, past the previous cleanup deadline.
        XCTAssertFalse(frame(engine).sprites.contains { $0.kind == .plow })
    }

    func testMeltFinishesWithEmptyFrameAndDisabledEmitter() {
        let engine = world(windows: [front])
        engine.blizzard()
        advance(engine, 3)
        engine.plow()
        let before = engine.snowDepth
        XCTAssertTrue(engine.hasContent)
        var settings = SnowSettings()
        settings.enabled = false
        engine.clear()
        advance(engine, 0.9, settings: settings)
        XCTAssertLessThan(engine.snowDepth, before * 0.6)
        XCTAssertGreaterThan(engine.snowDepth, 0)
        advance(engine, 2, settings: settings)
        XCTAssertFalse(engine.hasContent)
        XCTAssertEqual(engine.particleCount, 0)
        XCTAssertEqual(frame(engine).frost, 0)
        XCTAssertTrue(frame(engine).drifts.isEmpty)
    }

    func testIdleGateAndIndependentDisplayGrounds() {
        let engine = world(windows: [])
        let left = SnowDisplay(id: 12, rect: SIMD4(-480, 120, 480, 360))
        engine.updateWorld(displays: [screen, left], windows: [])
        var settings = SnowSettings()
        settings.idleOnly = true
        settings.backgroundSnow = false
        advance(engine, 2, settings: settings)
        XCTAssertEqual(engine.particleCount, 0)
        for _ in 0..<(30 * 12) { engine.step(dt: 1.0 / 30, settings: settings, cursor: nil, idleSeconds: 150) }
        let f = frame(engine)
        XCTAssertGreaterThan(f.sprites.count, 0)
        XCTAssertFalse(f.sprites.contains { $0.kind == .flake && $0.depth > 0.9 })
        XCTAssertEqual(Set(f.drifts.filter(\.isGround).map(\.y)), [560, 480])
        engine.updateWorld(displays: [screen], windows: [])
        XCTAssertEqual(frame(engine).drifts.filter(\.isGround).map(\.y), [560])
    }
}
