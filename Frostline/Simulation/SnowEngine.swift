import Foundation

// One world for all screens. Particles, cursor, roofs and window occluders share Quartz points.
final class SnowEngine {
    private var random: SnowRandom
    private var foregroundRandom: SnowRandom
    private var displays: [SnowDisplay] = []
    private var windows: [SnowWindow] = []
    private var roofs: [UInt32: SnowBank] = [:]
    private var grounds: [UInt32: SnowBank] = [:]
    private var activeRoofs: [SnowBank] = []
    private var activeGrounds: [SnowBank] = []
    private var collisionRows: [Int: [SnowBank]] = [:]
    private var particles: [FlurryParticle] = []
    private var foregroundFlakes: [FlurryParticle] = []
    private var elapsedSeconds = 0.0
    private var time: Float = 0
    private var previousCursor: SIMD2<Float>?
    private var frost: Float = 0
    private var spawnCredit: Float = 0
    private var emissionSeconds: Float = 0
    private var settleTimer: Float = 0
    private var timeToShed: Float = 2
    private var totalArea: Float = 0
    private var stormRemaining: Float = 0
    private var plowDelay: Float = 0
    private var meltRemaining: Float = 0
    private var welcome = true
    private let capacity = 5_300
    // At 10%, one menu bar of fresh snow takes 3,600 seconds of ordinary snowfall.
    private let secondsPerMenuBarAtFullRate: Float = 360
    private let clumpGravity: Float = 680

    init(seed: UInt64) {
        random = SnowRandom(state: seed)
        foregroundRandom = SnowRandom(state: seed ^ 0x71e2_3bda_80c4_f695)
        particles.reserveCapacity(capacity)
    }

    var particleCount: Int { particles.count + foregroundFlakes.count }
    var snowDepth: Float {
        max(activeRoofs.lazy.map(\.peak).max() ?? 0, activeGrounds.lazy.map(\.peak).max() ?? 0)
    }
    var hasContent: Bool {
        particleCount > 0 || meltRemaining > 0 || stormRemaining > 0 || plowDelay > 0 ||
        frost > 0.002 || snowDepth > 0.01 ||
        activeRoofs.contains { $0.truck != nil } || activeGrounds.contains { $0.truck != nil }
    }

    func updateWorld(displays: [SnowDisplay], windows: [SnowWindow]) {
        let previous = self.windows
        self.windows = windows
        self.displays = displays
        totalArea = displays.reduce(0) { $0 + $1.rect.z * $1.rect.w }
        activeGrounds.removeAll(keepingCapacity: true)
        for screen in displays {
            let r = screen.rect
            let bank = grounds[screen.id] ?? SnowBank(isGround: true, seed: random.next() * 10)
            grounds[screen.id] = bank
            bank.x = r.x
            bank.y = r.y + r.w
            bank.menuBarHeight = screen.menuBarHeight
            bank.depth = 0.025
            bank.reshape(width: r.z)
            bank.visible = true
            activeGrounds.append(bank)
        }
        grounds = grounds.filter { id, _ in displays.contains { $0.id == id } }

        // Window snapshots are occasional. Use their elapsed simulation time for drag velocity,
        // and never infer a fling from a newly visible or teleported window.
        activeRoofs.removeAll(keepingCapacity: true)
        for window in windows {
            let r = window.rect
            let existing = roofs[window.id]
            let bank = existing ?? SnowBank(isGround: false, seed: random.next() * 10)
            if existing == nil { roofs[window.id] = bank }
            let delta = SIMD2(r.x - bank.x, r.y - bank.y)
            let elapsed = Float(max(1.0 / 60, elapsedSeconds - bank.lastSnapshot))
            if bank.visible, elapsed <= 0.35, abs(delta.x) < 280, abs(delta.y) < 230 {
                bank.moved = delta / elapsed
            } else {
                bank.moved = .zero
            }
            bank.x = r.x
            bank.y = r.y
            // A spanning ledge needs enough headroom for the taller of its displays.
            bank.menuBarHeight = displays.lazy.filter {
                let s = $0.rect
                return r.x < s.x + s.z && r.x + r.z > s.x && r.y >= s.y && r.y < s.y + s.w
            }.map(\.menuBarHeight).max() ?? 24
            bank.depth = window.depth - 0.0001
            bank.reshape(width: r.z)
            bank.visible = true
            bank.lastSnapshot = elapsedSeconds
            activeRoofs.append(bank)
        }
        let ids = Set(windows.map(\.id))
        for w in previous where !ids.contains(w.id) {
            roofs[w.id]?.visible = false
            roofs[w.id]?.hiddenSince = elapsedSeconds
            roofs[w.id]?.truck = nil
            if meltRemaining > 0 { roofs[w.id]?.fade(by: 0) }
        }
        // Retain temporarily minimized windows and windows on inactive Spaces.
        roofs = roofs.filter { $0.value.visible || elapsedSeconds - $0.value.hiddenSince < 1800 }
        if roofs.count > max(256, windows.count) {
            let expired = roofs.filter { !$0.value.visible }.sorted { $0.value.hiddenSince < $1.value.hiddenSince }
            for (id, _) in expired.prefix(roofs.count - max(256, windows.count)) { roofs.removeValue(forKey: id) }
        }

        collisionRows.removeAll(keepingCapacity: true)
        for roof in activeRoofs { register(roof, upper: roof.y - max(53, roof.menuBarHeight)) }
        for (screen, ground) in zip(displays, activeGrounds) {
            register(ground, upper: ground.y - max(66, ground.menuBarHeight, screen.rect.w * 0.39))
        }
    }

    private func register(_ bank: SnowBank, upper: Float) {
        for row in Int(floor(upper / 64))...Int(floor((bank.y + 16) / 64)) {
            collisionRows[row, default: []].append(bank)
        }
    }

    func blizzard() {
        stormRemaining = 22
        plowDelay = 0
        meltRemaining = 0
    }

    func cancelPendingPlow() {
        plowDelay = 0
    }

    func scheduledPlow(settings: SnowSettings) {
        if settings.plowIntervalMinutes != nil && stormRemaining == 0 && plowDelay == 0 { plow() }
    }

    func plow() {
        var delay: Float = 0
        for bank in activeRoofs where bank.truck == nil && bank.width >= 140 {
            let exposed = (0..<6).contains { sample in
                let lx = bank.width * (Float(sample) + 0.5) / 6
                return !covered(x: bank.x + lx, y: bank.surface(at: lx) - 1, depth: bank.depth)
            }
            guard exposed else { continue }
            let below: (Float) -> Bool = { x in
                self.activeRoofs.contains { $0 !== bank && $0.y > bank.y && x >= $0.x && x <= $0.x + $0.width }
            }
            let blockedLeft = below(bank.x - 10)
            let blockedRight = below(bank.x + bank.width + 10)
            let direction: Float = blockedLeft == blockedRight ? (random.next() < 0.5 ? 1 : -1) : (blockedLeft ? 1 : -1)
            startTruck(bank, direction: direction, delay: delay)
            delay = min(2, delay + 0.28)
        }
        for bank in activeGrounds where bank.truck == nil {
            startTruck(bank, direction: random.next() < 0.5 ? 1 : -1, delay: delay)
        }
    }

    private func startTruck(_ bank: SnowBank, direction: Float, delay: Float) {
        let length: Float = bank.isGround ? min(135, 78 + bank.peak * 0.3) : min(60, 40 + bank.peak * 0.65)
        bank.truck = SnowTruck(direction: direction, blade: direction > 0 ? 0 : bank.width, size: length, delay: delay)
    }

    func clear() {
        stormRemaining = 0
        plowDelay = 0
        welcome = false
        meltRemaining = hasContent ? 1.8 : 0
        for bank in roofs.values {
            bank.truck = nil
            if !bank.visible { bank.fade(by: 0) }
        }
        for bank in activeGrounds { bank.truck = nil }
    }

    func step(dt input: Float, settings: SnowSettings, cursor: SIMD2<Float>?, idleSeconds: Double) {
        let dt = min(0.1, max(0, input))
        guard dt > 0 else { return }
        elapsedSeconds += Double(dt)
        // Wrap the periodic visual phases so small frame deltas remain visible after days of uptime.
        time = Float(elapsedSeconds.truncatingRemainder(dividingBy: 200 * Double.pi))
        if meltRemaining > 0 {
            let factor = max(0, 1 - dt / meltRemaining)
            meltRemaining = max(0, meltRemaining - dt)
            for bank in activeGrounds { bank.fade(by: factor) }
            for bank in activeRoofs { bank.fade(by: factor) }
            frost *= factor
            let flakeFallStep = dt * settings.fallSpeed
            func melt(_ flakes: inout [FlurryParticle]) {
                if meltRemaining == 0 { flakes.removeAll(keepingCapacity: true); return }
                for i in flakes.indices {
                    let step = flakes[i].motionStep(dt: dt, flakeFallStep: flakeFallStep)
                    flakes[i].position += flakes[i].velocity * step
                    flakes[i].alpha *= factor
                }
            }
            melt(&particles)
            melt(&foregroundFlakes)
            previousCursor = cursor
            return
        }
        let storm = stormRemaining > 0
        if storm {
            stormRemaining = max(0, stormRemaining - dt)
        }
        if settings.plowIntervalMinutes == nil {
            cancelPendingPlow()
        } else if storm && stormRemaining == 0 {
            plowDelay = 6
        } else if plowDelay > 0 {
            plowDelay = max(0, plowDelay - dt)
            if plowDelay == 0 { plow() }
        }
        guard !displays.isEmpty else { return }

        let idle = idleSeconds >= Double(settings.idleThresholdMinutes * 60)
        let boost: Float = idle && settings.idleBoost ? 1.85 : 1
        let snowing = settings.enabled && (storm || !settings.idleOnly || idle)
        let wind = (settings.wind * 82 + (storm ? 92 : 0)) * (0.65 + 0.37 * sin(time * 0.37))
        let frostTarget: Float = settings.cornerFrost && settings.enabled ? (storm ? 0.84 : (idle && settings.idleBoost ? 0.68 : 0)) : 0
        frost += (frostTarget - frost) * min(1, dt * (storm ? 0.35 : 0.11))
        if frost < 0.001 { frost = 0 }

        for bank in activeRoofs { bank.maxHeight = max(bank.menuBarHeight, storm ? 46 : 26) }
        for (screen, bank) in zip(displays, activeGrounds) {
            bank.maxHeight = storm ? screen.rect.w * 0.36 : min(64, screen.rect.w * 0.08)
        }
        // Older sliders stored fractional percentages while displaying whole ones.
        let accumulation = (min(1, max(0, settings.accumulation)) * 100).rounded() / 100
        if snowing {
            emitFlakes(dt: dt, settings: settings, wind: wind, boost: boost, storm: storm)
            if storm && accumulation > 0 {
                blowDrifts(dt: dt, accumulation: accumulation,
                           protectShelteredLedges: settings.snowOnLowerWindows || settings.foregroundSnow)
            }
        }
        if settings.cursorSweep, let c = cursor, let old = previousCursor { brush(from: old, to: c, dt: dt) }
        previousCursor = cursor
        for bank in activeRoofs where bank.moved != .zero {
            if settings.shakeSnow { shake(bank) }
            bank.moved = .zero
        }
        let deposition = accumulation * (storm ? 2.8 : 1)
        let sweepCursor = settings.cursorSweep ? cursor : nil
        moveParticles(&particles, dt: dt, wind: wind, cursor: sweepCursor, depositScale: deposition, settings: settings)
        if settings.foregroundSnow {
            moveParticles(&foregroundFlakes, dt: dt, wind: wind, cursor: sweepCursor,
                          depositScale: deposition * settings.foregroundAccumulationRatio, settings: settings)
        } else if !foregroundFlakes.isEmpty {
            foregroundFlakes.removeAll(keepingCapacity: true)
        }
        if settings.enabled && settings.snowOnLowerWindows && activeRoofs.count > 1 {
            timeToShed -= dt
            if timeToShed <= 0 {
                timeToShed = 2 + random.next() * 3
                shedFromUpperLedge()
            }
        }
        settleTimer += dt
        if settleTimer >= 1.0 / 30 {
            settleTimer.formTruncatingRemainder(dividingBy: 1.0 / 30)
            for bank in activeRoofs {
                bank.settle()
                spillEnds(bank)
            }
            for bank in activeGrounds { bank.settle() }
        }
        for bank in activeRoofs where bank.truck != nil { drive(bank, dt: dt) }
        for bank in activeGrounds where bank.truck != nil { drive(bank, dt: dt) }
    }

    private func emitFlakes(dt: Float, settings: SnowSettings, wind: Float, boost: Float, storm: Bool) {
        let density: Float = settings.quality == .battery ? 0.55 : (settings.quality == .balanced ? 0.83 : 1)
        let normalTarget = min(2600, (170 + 920 * settings.snowfall) * totalArea / 1_400_000 * boost * density)
        let target = storm ? min(4950, normalTarget + (22 - stormRemaining) * 860) :
            (settings.snowfall > 0 ? normalTarget : 0)
        guard target > 0 else { return }
        let start = welcome
        if start { spawnCredit += min(220, normalTarget * 0.45); welcome = false }
        let deficit = target - Float(particles.count)
        if deficit > 0 {
            spawnCredit += deficit * dt * (storm ? 1.75 : 0.25)
            emissionSeconds += dt
        }
        let count = min(capacity - particles.count, Int(spawnCredit))
        guard count > 0 else { return }
        spawnCredit -= Float(count)
        // Share this batch's actual snowfall time among the flakes that can land.
        // Screens are sampled by area, so width / screen probability = totalArea / screen height.
        let distantFraction: Float = settings.backgroundSnow ? 0.42 : 0
        let nearFraction: Float = storm ? 0.04 : 0
        let settlingFraction = 1 - distantFraction - nearFraction
        let meanSettlingSize: Float = 2 + 4.8 / 2
        let weightedArea = totalArea * emissionSeconds /
            (Float(count) * settlingFraction * meanSettlingSize * secondsPerMenuBarAtFullRate)
        emissionSeconds = 0
        let foregroundRatio = settings.foregroundSnow && !start ? settings.foregroundSnowfallRatio : 0
        let foregroundLimit = Int((Float(capacity) * foregroundRatio).rounded(.up))
        for _ in 0..<count {
            var selection = random.next() * totalArea
            var screen = displays[displays.count - 1]
            for d in displays {
                selection -= d.rect.z * d.rect.w
                if selection <= 0 { screen = d; break }
            }
            let r = screen.rect
            let u = random.next()
            let far = u < distantFraction
            let near = u > 1 - nearFraction
            let size: Float = far ? 1.1 + random.next() * 2.1 :
                (near ? 8 + random.next() * 11 : 2.0 + random.next() * 4.8)
            let fall: Float = (far ? 27 : (near ? 135 : 54)) + random.next() * (near ? 80 : 48)
            let x = r.x + random.next() * r.z
            var y = r.y + ((start || (storm && random.next() < 0.40)) ? random.next() * r.w : -size)
            // A settling flake seeded between two roofs would bypass the one that catches the snow.
            if (settings.snowOnLowerWindows || settings.foregroundSnow) && !far && !near && y > r.y &&
                isBetweenLedges(x: x, y: y, on: screen) {
                y = r.y - size
            }
            let flake = FlurryParticle(position: SIMD2(x, y),
                velocity: SIMD2(wind * (far ? 0.36 : 1), fall),
                size: size, depth: far ? 0.94 : (near ? 0.012 : 0.085),
                alpha: far ? 0.28 + random.next() * 0.4 : 0.56 + random.next() * 0.40,
                phase: random.next() * 6.28, ttl: (r.w + 100) / fall + 1,
                floor: r.y + r.w + size,
                area: far || near ? 0 : weightedArea * size * screen.menuBarHeight / r.w,
                kind: near ? .softFlake : .flake)
            particles.append(flake)
            if foregroundFlakes.count < foregroundLimit && foregroundRandom.next() < foregroundRatio {
                // Normalize for the emission rate at birth. The independent accumulation setting
                // is applied on impact, even when the sliders change while flakes are airborne.
                var front = flake
                front.area /= foregroundRatio
                emitInFrontOfWindows(front, on: screen, limit: foregroundLimit)
            }
        }
    }

    private func emitInFrontOfWindows(_ flake: FlurryParticle, on screen: SnowDisplay, limit: Int) {
        let r = screen.rect
        for (window, bank) in zip(windows, activeRoofs) {
            guard foregroundFlakes.count < limit else { break }
            guard bank.y < r.y + r.w, bank.y + window.rect.w > r.y,
                  bank.x < r.x + r.z, bank.x + bank.width > r.x else { continue }
            // Sample the screen width so a small window receives the same flux per point as a large one.
            let x = r.x + foregroundRandom.next() * r.z
            let lx = x - bank.x
            guard lx >= 0, lx < bank.width else { continue }
            let y = max(r.y, bank.y + bank.rim[bank.column(lx)] + 1)
            guard y < r.y + r.w, !covered(x: x, y: y, depth: bank.depth) else { continue }
            var front = flake
            front.position = SIMD2(x, y)
            front.depth = bank.depth - 0.0002
            front.sourceWindowID = window.id
            front.phase = foregroundRandom.next() * 6.28
            foregroundFlakes.append(front)
        }
    }

    private func blowDrifts(dt: Float, accumulation: Float, protectShelteredLedges: Bool) {
        let ramp = min(1, (22 - stormRemaining) / 3, stormRemaining / 2)
        let driftFraction = dt * ramp * accumulation / secondsPerMenuBarAtFullRate
        for bank in activeGrounds {
            let areaPerSample = driftFraction * bank.menuBarHeight * bank.width / 12
            for _ in 0..<12 {
                let x = random.next() * bank.width
                let dune = bank.dune[bank.column(x)]
                bank.deposit(at: x, area: areaPerSample * dune, radius: 54)
            }
        }
        for bank in activeRoofs {
            let x = random.next() * bank.width
            let worldX = bank.x + x
            guard !covered(x: worldX, y: bank.y - 1, depth: bank.depth) else { continue }
            if protectShelteredLedges, let display = display(at: worldX, y: bank.y),
               ledgeAbove(bank, at: worldX, on: display) != nil { continue }
            bank.deposit(at: x, area: driftFraction * bank.menuBarHeight * bank.width * 0.85, radius: 12)
        }
    }

    private func covered(x: Float, y: Float, depth: Float) -> Bool {
        for window in windows {
            if window.depth >= depth { break }
            let r = window.rect
            if x >= r.x && x < r.x + r.z && y >= r.y && y < r.y + r.w { return true }
        }
        return false
    }

    private func landed(_ p: FlurryParticle, from previousY: Float, scale: Float) -> Bool {
        let x = p.position.x, y = p.position.y
        let endRow = Int(floor(y / 64))
        let startRow = Int(floor(previousY / 64))
        // A fast flake can cross several ledges in one frame. Catch it on the first surface.
        var first: SnowBank?
        var firstY = Float.infinity
        for row in startRow...endRow {
            guard let candidates = collisionRows[row] else { continue }
            for bank in candidates {
                let lx = x - bank.x
                guard lx >= 0, lx <= bank.width else { continue }
                let surface = bank.surface(at: lx)
                guard previousY <= surface + 0.5, y >= surface, surface < firstY,
                      bank.isGround || !covered(x: x, y: surface - 1, depth: bank.depth) else { continue }
                // Wind can carry a flake across the rounded lip it started in front of.
                if let source = p.sourceWindowID, roofs[source] === bank { continue }
                first = bank
                firstY = surface
            }
        }
        guard let bank = first else { return false }
        let mass = p.kind == .clump ? p.area : p.area * scale
        bank.deposit(at: x - bank.x, area: mass, radius: max(4, p.size * 1.2))
        return true
    }

    private func display(at x: Float, y: Float) -> SnowDisplay? {
        displays.first {
            let r = $0.rect
            return x >= r.x && x < r.x + r.z && y >= r.y && y < r.y + r.w
        }
    }

    private func isBetweenLedges(x: Float, y: Float, on screen: SnowDisplay) -> Bool {
        var above = false, below = false
        for bank in activeRoofs {
            guard x >= bank.x, x <= bank.x + bank.width,
                  bank.y >= screen.rect.y, bank.y < screen.rect.y + screen.rect.w else { continue }
            if y > bank.surface(at: x - bank.x) + 0.5 { above = true }
            else { below = true }
            if above && below { return true }
        }
        return false
    }

    private func ledgeAbove(_ lower: SnowBank, at x: Float, on screen: SnowDisplay) -> SnowBank? {
        var nearest: SnowBank?
        for bank in activeRoofs {
            guard bank.y < lower.y, bank.y >= screen.rect.y, bank.y > (nearest?.y ?? -.infinity),
                  x >= bank.x, x <= bank.x + bank.width,
                  !covered(x: x, y: bank.y - 1, depth: bank.depth) else { continue }
            nearest = bank
        }
        return nearest
    }

    private func shedFromUpperLedge() {
        guard particles.count < capacity else { return }
        let start = Int(random.next() * Float(activeRoofs.count))
        for offset in activeRoofs.indices {
            let lower = activeRoofs[(start + offset) % activeRoofs.count]
            let x = lower.x + random.next() * lower.width
            let landingY = lower.surface(at: x - lower.x)
            guard !covered(x: x, y: landingY - 1, depth: lower.depth),
                  let screen = display(at: x, y: lower.y),
                  let upper = ledgeAbove(lower, at: x, on: screen) else { continue }
            let lx = x - upper.x
            let column = upper.column(lx)
            let lipY = upper.y + upper.rim[column] + 1
            guard upper.heights[column] >= 3, lipY + 2 < landingY else { continue }
            let radius = 4 + random.next() * 4
            let area = upper.scoop(from: lx - radius, to: lx + radius, fraction: 0.55)
            // Start just under the lip. From here on the clump follows gravity and live window geometry.
            scatter(at: SIMD2(x, lipY), velocity: SIMD2((random.next() - 0.5) * 12, 12),
                    area: area, depth: upper.depth - 0.0002, floor: screen.rect.y + screen.rect.w)
            return
        }
    }

    private func moveParticles(_ particles: inout [FlurryParticle], dt: Float, wind: Float, cursor: SIMD2<Float>?,
                               depositScale: Float, settings: SnowSettings) {
        let flakeFallStep = dt * settings.fallSpeed
        var i = 0
        while i < particles.count {
            var p = particles[i]
            let oldY = p.position.y
            let step = p.motionStep(dt: dt, flakeFallStep: flakeFallStep)
            // A flake's lifetime is measured at its original fall speed.
            p.ttl -= step.y
            switch p.kind {
            case .flake, .softFlake:
                // Fine powder keeps its original motion when emitted in front of a window.
                let far = p.kind == .flake && p.area == 0
                if far && !settings.backgroundSnow { p.ttl = 0 }
                let drift = sin(time * 1.4 + p.phase) * (far ? 10 : 24)
                p.velocity.x += (wind * (far ? 0.36 : 1) + drift - p.velocity.x) * min(1, dt * 1.2)
                if let c = cursor {
                    let offset = p.position - c
                    let d2 = offset.x * offset.x + offset.y * offset.y
                    if d2 > 1 && d2 < 2304 {
                        p.velocity.x += (offset.x - 0.45 * offset.y) * dt * (1 - d2 / 2304) * 9
                    }
                }
            case .clump, .powder:
                p.velocity.y += dt * (p.kind == .clump ? clumpGravity : 180)
            case .exhaust:
                p.size += 7 * dt
                p.velocity.x *= max(0, 1 - 0.6 * dt)
            case .plow: break
            }
            p.position += p.velocity * step
            let gone = p.ttl <= 0 ||
                (p.area > 0 && p.position.y >= oldY &&
                 landed(p, from: oldY, scale: depositScale)) || p.position.y > p.floor
            if gone {
                if i != particles.count - 1 { particles[i] = particles[particles.count - 1] }
                particles.removeLast()
            } else {
                particles[i] = p
                i += 1
            }
        }
    }

    private func scatter(at point: SIMD2<Float>, velocity: SIMD2<Float>, area: Float, depth: Float,
                         kind: SnowSpriteKind = .clump, size: Float? = nil, floor: Float? = nil) {
        guard particles.count < capacity else { return }
        let diameter = size ?? min(13, max(2, sqrt(area) * 0.85))
        let clumpLifetime: Float = floor.map { sqrt(2 * max(0, $0 - point.y) / clumpGravity) + 1 } ?? 4
        particles.append(FlurryParticle(position: point, velocity: velocity, size: diameter,
            depth: depth, alpha: kind == .exhaust ? 0.49 : 0.9,
            phase: random.next() * 6.28, ttl: kind == .clump ? clumpLifetime : 0.7 + random.next() * 0.35,
            floor: floor ?? point.y + 2300, area: area, kind: kind))
    }

    private func spillEnds(_ bank: SnowBank) {
        guard bank.peak > 2.2 else { return }
        for dir: Float in [-1, 1] {
            let end = dir < 0 ? 0 : bank.heights.count - 1
            let excess = bank.heights[end] - 1.8
            guard excess > 0.7 else { continue }
            let lx = bank.localX(end)
            bank.heights[end] = 1.8
            guard !covered(x: bank.x + lx, y: bank.y - 1, depth: bank.depth) else { continue }
            scatter(at: SIMD2(bank.x + lx + dir * 2, bank.y + bank.rim[end] - 1),
                    velocity: SIMD2(dir * (16 + random.next() * 27), -7),
                    area: excess * SnowBank.spacing, depth: bank.depth - 0.0001)
        }
    }

    private func shake(_ bank: SnowBank) {
        let vx = bank.moved.x, vy = max(0, bank.moved.y)
        let speed = sqrt(vx * vx + vy * vy)
        guard speed > 440, bank.peak > 0.2 else { return }
        let fraction = min(0.72, (speed - 440) / 1350)
        var lx: Float = 0
        while lx < bank.width {
            let y = bank.surface(at: lx)
            if !covered(x: bank.x + lx, y: y - 1, depth: bank.depth) {
                let area = bank.scoop(from: lx, to: lx + 7.4, fraction: fraction)
                if area > 0.4 {
                    scatter(at: SIMD2(bank.x + lx, y - 2),
                            velocity: SIMD2(-vx * 0.22 + (random.next() - 0.5) * 45, -65 - random.next() * 90),
                            area: area, depth: bank.depth - 0.0001)
                }
            }
            lx += 7.5
        }
    }

    private func brush(from old: SIMD2<Float>, to cursor: SIMD2<Float>, dt: Float) {
        let delta = cursor - old
        let distance = sqrt(delta.x * delta.x + delta.y * delta.y)
        guard distance > dt * 290, distance < 320 else { return }
        let steps = max(1, Int(ceil(distance / 11)))
        for sample in 1...steps {
            let point = old + delta * (Float(sample) / Float(steps))
            func sweep(_ bank: SnowBank) -> Bool {
                let lx = point.x - bank.x
                guard bank.peak > 0.2, lx >= 0, lx <= bank.width else { return false }
                let top = bank.surface(at: lx)
                guard point.y >= top - 6, point.y <= bank.y + 4,
                      !covered(x: point.x, y: point.y, depth: bank.depth) else { return false }
                let area = bank.scoop(from: lx - 7, to: lx + 7, fraction: min(0.88, distance / dt / 1250))
                if area > 0.4 {
                    scatter(at: SIMD2(point.x, top - 2), velocity: SIMD2(delta.x / dt * 0.36, -130),
                            area: area, depth: bank.depth - 0.0001)
                    scatter(at: SIMD2(point.x, top - 2), velocity: SIMD2(delta.x / dt * 0.18, -60),
                            area: 0, depth: bank.depth - 0.0002, kind: .powder, size: 3)
                }
                return area > 0
            }
            if !activeGrounds.contains(where: sweep) { _ = activeRoofs.contains(where: sweep) }
        }
    }

    private func drive(_ bank: SnowBank, dt: Float) {
        guard var truck = bank.truck else { return }
        truck.age += dt
        if truck.age < truck.delay { bank.truck = truck; return }
        let dir = truck.direction
        let oldBlade = truck.blade
        let speed = (bank.isGround ? 215 : 148) * min(1, (truck.age - truck.delay) * 3.5)
        truck.blade += dir * speed * dt
        // The blade continuously picks up the pile it pushed on the previous frame.
        // Mass pushed past the edge is released in clumps instead of vanishing.
        let next = truck.blade + dir * 3
        let load = bank.scoop(from: oldBlade - dir * truck.size * 0.88, to: next, fraction: 1)
        if load > 0.02 {
            if next * dir < (dir > 0 ? bank.width - 5 : -5) {
                let spread = min(23, max(6, sqrt(load) * 0.95))
                // Snow above the blade breaks into clumps that can land again.
                let bladeHeight = truck.size * 0.36
                let excess = push(load, on: bank, from: next, direction: dir, span: spread, cap: bladeHeight)
                if excess > 0.1 {
                    scatter(at: SIMD2(bank.x + next + dir * 3, bank.y - bladeHeight - 2),
                            velocity: SIMD2(dir * (speed + 42 + random.next() * 78), -110 - random.next() * 125),
                            area: excess, depth: bank.depth - 0.0002)
                }
            } else {
                let edge = dir > 0 ? bank.width : 0
                scatter(at: SIMD2(bank.x + edge + dir * 3, bank.y - 6),
                        velocity: SIMD2(dir * (70 + random.next() * 45), -45 - random.next() * 60),
                        area: load, depth: bank.depth - 0.0002)
            }
            truck.spray += dt
            if truck.spray > 0.055 {
                truck.spray = 0
                scatter(at: SIMD2(bank.x + truck.blade, bank.surface(at: truck.blade)),
                        velocity: SIMD2(dir * (35 + random.next() * 75), -54 - random.next() * 40),
                        area: 0, depth: bank.depth - 0.0002, kind: .powder, size: 2.5 + random.next() * 1.8)
            }
        }
        truck.exhaust += dt
        if truck.exhaust > 0.14 {
            truck.exhaust = 0
            let pipe = SIMD2(bank.x + truck.blade - dir * truck.size * 0.68, bank.y - truck.size * 0.45)
            scatter(at: pipe, velocity: SIMD2(-dir * 18, -30), area: 0,
                    depth: bank.depth - 0.0002, kind: .exhaust, size: truck.size * 0.06)
        }
        let outside = dir > 0 ? truck.blade >= bank.width + truck.size : truck.blade <= -truck.size
        bank.truck = outside ? nil : truck
    }

    private func push(_ load: Float, on bank: SnowBank, from start: Float,
                      direction: Float, span: Float, cap: Float) -> Float {
        let first = bank.column(start)
        let last = bank.column(start + direction * span)
        let count = abs(last - first) + 1
        let sum = Float(count * (count + 1)) / 2
        var excess: Float = 0
        for offset in 0..<count {
            let i = first + (direction > 0 ? offset : -offset)
            bank.heights[i] += load / SnowBank.spacing * Float(count - offset) / sum
            if bank.heights[i] > cap {
                excess += (bank.heights[i] - cap) * SnowBank.spacing
                bank.heights[i] = cap
            }
            bank.peak = max(bank.peak, bank.heights[i])
        }
        return excess
    }

    func makeFrame(into frame: inout SnowFrame) {
        frame.time = time
        frame.frost = frost
        frame.windows = windows
        frame.drifts.removeAll(keepingCapacity: true)
        frame.sprites.removeAll(keepingCapacity: true)
        frame.sprites.reserveCapacity(particleCount + activeRoofs.count + activeGrounds.count)
        func appendParticles(_ flakes: [FlurryParticle]) {
            for p in flakes {
                let rotating = p.kind == .flake || p.kind == .clump
                let fade = min(1, max(0, p.ttl) * 2)
                frame.sprites.append(SnowSprite(center: p.position, size: SIMD2(repeating: p.size),
                    depth: p.depth, opacity: p.alpha * fade,
                    angle: rotating ? p.phase + time * 0.35 : 0, kind: p.kind))
            }
        }
        appendParticles(particles)
        appendParticles(foregroundFlakes)
        func appendBank(_ bank: SnowBank) {
            if bank.peak > 0.02 {
                frame.drifts.append(SnowDrift(x: bank.x, y: bank.y, spacing: SnowBank.spacing,
                    depth: bank.depth, isGround: bank.isGround, heights: bank.heights))
            }
            if let truck = bank.truck, truck.age >= truck.delay {
                let pop = min(1, (truck.age - truck.delay) * 5 + 0.08)
                let size = SIMD2(truck.size, truck.size * 0.57) * pop
                let lx = truck.blade - truck.direction * size.x * 0.48
                let bob = sin(truck.age * 17) * 0.45
                let center = SIMD2(bank.x + lx, bank.y - size.y * 0.5 + bob)
                frame.sprites.append(SnowSprite(center: center, size: size, depth: bank.depth - 0.0002,
                    opacity: 1, angle: sin(truck.age * 12) * 0.012, kind: .plow, facing: truck.direction))
            }
        }
        for bank in activeRoofs.reversed() { appendBank(bank) }
        for bank in activeGrounds { appendBank(bank) }
    }
}

private struct FlurryParticle {
    var position: SIMD2<Float>
    var velocity: SIMD2<Float>
    var size: Float
    var depth: Float
    var alpha: Float
    var phase: Float
    var ttl: Float
    var floor: Float
    var area: Float
    var kind: SnowSpriteKind
    var sourceWindowID: UInt32?

    func motionStep(dt: Float, flakeFallStep: Float) -> SIMD2<Float> {
        let verticalStep = kind == .flake || kind == .softFlake ? flakeFallStep : dt
        return SIMD2(dt, verticalStep)
    }
}

private struct SnowRandom {
    var state: UInt64
    mutating func next() -> Float {
        state &+= 0x9e3779b97f4a7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
        z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
        return Float((z ^ (z >> 31)) >> 40) / 16_777_216
    }
}
