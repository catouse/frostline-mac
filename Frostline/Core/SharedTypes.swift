import Foundation

// Geometry is in global Quartz points, with y increasing downwards.
// Rectangles use (minX, minY, width, height). Smaller depth is closer.
struct SnowDisplay: Equatable {
    var id: UInt32
    var rect: SIMD4<Float>
    var menuBarHeight: Float = 24  // Logical points.
}

struct SnowWindow: Equatable {
    var id: UInt32
    var rect: SIMD4<Float>
    var depth: Float
}

enum SnowQuality: String, Codable, CaseIterable { case high, balanced, battery }
enum SnowAction { case blizzard, plow, scheduledPlow, clear }

struct SnowSettings: Codable, Equatable {
    var enabled = true
    var snowfall: Float = 0.42

    static let fallSpeedRange: ClosedRange<Float> = 0.25...2
    private var customFallSpeed: Float?
    var fallSpeed: Float {
        get { Self.fallSpeedOverride(customFallSpeed) ?? 1 }
        set { customFallSpeed = Self.fallSpeedOverride(newValue) }
    }

    private static func fallSpeedOverride(_ value: Float?) -> Float? {
        guard let value, value.isFinite, value != 1 else { return nil }
        return min(fallSpeedRange.upperBound, max(fallSpeedRange.lowerBound, value))
    }

    var accumulation: Float = 0.50
    var wind: Float = 0.30
    var plowIntervalMinutes: Int? = 60  // nil means manual dispatch only.
    var idleBoost = true
    var idleOnly = false
    var idleThresholdMinutes = 2
    var backgroundSnow = true
    // Older preferences omit these opt-in settings. Keep off as an absent key.
    private var foregroundSnowEnabled: Bool?
    var foregroundSnow: Bool {
        get { foregroundSnowEnabled == true }
        set { foregroundSnowEnabled = newValue ? true : nil }
    }
    // Missing ratios preserve the original half-rate foreground effect.
    private var customForegroundSnowfallRatio: Float?
    var foregroundSnowfallRatio: Float {
        get { Self.customRatio(customForegroundSnowfallRatio) ?? 0.5 }
        set { customForegroundSnowfallRatio = Self.customRatio(newValue) }
    }
    private var customForegroundAccumulationRatio: Float?
    var foregroundAccumulationRatio: Float {
        get { Self.customRatio(customForegroundAccumulationRatio) ?? 0.5 }
        set { customForegroundAccumulationRatio = Self.customRatio(newValue) }
    }

    private static func customRatio(_ value: Float?) -> Float? {
        guard let value, value.isFinite, value != 0.5 else { return nil }
        return min(1, max(0, value))
    }
    private var lowerWindowSnowEnabled: Bool?
    var snowOnLowerWindows: Bool {
        get { lowerWindowSnowEnabled == true }
        set { lowerWindowSnowEnabled = newValue ? true : nil }
    }
    var cornerFrost = true
    var cursorSweep = true
    var shakeSnow = true
    var quality = SnowQuality.high
    var launchAtLogin = false
}

enum SnowSpriteKind: UInt32 { case flake, softFlake, clump, powder, exhaust, plow }

struct SnowSprite {
    var center: SIMD2<Float>
    var size: SIMD2<Float>  // Full size in points, including the blade for a plow.
    var depth: Float
    var opacity: Float
    var angle: Float       // Radians, clockwise.
    var kind: SnowSpriteKind
    var facing: Float = 1 // +1 right, -1 left.
}

struct SnowDrift {
    var x: Float
    var y: Float           // Baseline of the ledge.
    var spacing: Float
    var depth: Float
    var isGround: Bool
    var heights: [Float]
}

struct SnowFrame {
    var windows: [SnowWindow] = []
    var drifts: [SnowDrift] = []
    var sprites: [SnowSprite] = []
    var frost: Float = 0
    var time: Float = 0
}
