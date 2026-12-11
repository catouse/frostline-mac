import Foundation

/// Heights are measured above the curved window rim, in desktop points.
final class SnowBank {
    static let spacing: Float = 2.5
    var x: Float = 0
    var y: Float = 0
    var width: Float = 0
    var depth: Float = 0
    var hiddenSince: Double = 0
    var lastSnapshot: Double = 0
    var visible = false
    var menuBarHeight: Float = 24
    var maxHeight: Float = 25
    let isGround: Bool
    let seed: Float
    var heights: [Float] = []
    var rim: [Float] = []
    var dune: [Float] = []
    var peak: Float = 0
    var moved = SIMD2<Float>.zero
    var truck: SnowTruck?

    init(isGround: Bool, seed: Float) {
        self.isGround = isGround
        self.seed = seed
    }

    func reshape(width: Float) {
        guard self.width != width else { return }
        self.width = width
        // Oversized off-screen windows can report very large bounds.
        let count = max(2, min(65_536, Int(ceil(width / Self.spacing)) + 1))
        if count > heights.count { heights += repeatElement(0, count: count - heights.count) }
        else if count < heights.count { heights.removeLast(heights.count - count) }
        rim = (0..<count).map { i in
            guard !isGround else { return 0 }
            let radius = min(12, width * 0.5)
            let offset = max(0, radius - min(localX(i), width - localX(i)))
            return radius - sqrt(max(0, radius * radius - offset * offset))
        }
        dune = (0..<count).map { i in
            let x = localX(i)
            return 0.75 + 0.17 * sin(x * 0.006 + seed) + 0.08 * cos(x * 0.015 + seed)
        }
    }

    func localX(_ i: Int) -> Float { min(width, Float(i) * Self.spacing) }
    func column(_ lx: Float) -> Int { max(0, min(heights.count - 1, Int(lx / Self.spacing))) }
    func surface(at lx: Float) -> Float {
        let i = column(lx)
        let j = min(i + 1, heights.count - 1)
        let t = min(1, max(0, (lx - localX(i)) / max(0.001, localX(j) - localX(i))))
        let a = rim[i] - heights[i]
        return y + a + (rim[j] - heights[j] - a) * t
    }

    /// Normalized triangular kernel distributes a flake's area across neighboring columns.
    func deposit(at lx: Float, area: Float, radius: Float) {
        guard area > 0 else { return }
        let lo = column(lx - radius)
        let hi = min(heights.count - 1, column(lx + radius) + 1)
        var total: Float = 0
        for i in lo...hi { total += max(0, 1 - abs(localX(i) - lx) / radius) }
        guard total > 0 else { return }
        let scale = area / (total * Self.spacing)
        for i in lo...hi {
            let weight = max(0, 1 - abs(localX(i) - lx) / radius)
            let cap = isGround ? max(menuBarHeight, maxHeight * dune[i]) : maxHeight
            heights[i] = min(max(cap, heights[i]), heights[i] + scale * weight)
            peak = max(peak, heights[i])
        }
    }

    func scoop(from a: Float, to b: Float, fraction: Float) -> Float {
        let lo = min(a,b), hi = max(a,b)
        guard hi >= 0, lo <= width else { return 0 }
        var sum: Float = 0
        for i in column(lo)...column(hi) {
            let amount = heights[i] * fraction
            heights[i] -= amount
            sum += amount
        }
        return sum * Self.spacing
    }

    /// Pairwise flux conserves mass. The curved rim makes snow slide towards the ends.
    func settle() {
        guard peak > 0 else { return }
        let slope = (isGround ? 0.56 : 1.08) * Self.spacing
        // A shallow snowpack rests on the ledge. Continual diffusion of tiny height
        // differences otherwise drains even the center of a window over an hour.
        let restingDifference = 0.2 * Self.spacing
        var high: Float = 0
        for i in 1..<heights.count {
            let a = heights[i - 1], b = heights[i]
            let diff = a - b - (rim[i - 1] - rim[i])
            let flux: Float
            if abs(diff) > slope {
                let transfer = (abs(diff) - slope) * 0.44
                flux = diff > 0 ? min(a, transfer) : -min(b, transfer)
            } else {
                let excess = max(0, abs(a - b) - restingDifference)
                flux = (a > b ? excess : -excess) * 0.045
            }
            // Most neighboring columns in ordinary snowfall are already at rest.
            if flux != 0 {
                heights[i - 1] = a - flux
                heights[i] = b + flux
            }
            high = max(high, a - flux)
        }
        peak = max(high, heights.last ?? 0)
    }

    func fade(by factor: Float) {
        guard peak > 0 else { return }
        for i in heights.indices { heights[i] *= factor }
        peak *= factor
    }
}

struct SnowTruck {
    var direction: Float
    var blade: Float
    var size: Float
    var delay: Float
    var age: Float = 0
    var exhaust: Float = 0
    var spray: Float = 0
}
