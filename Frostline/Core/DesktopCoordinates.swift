import CoreGraphics

enum DesktopCoordinates {
    // Cocoa uses the lower left of the primary screen; Quartz uses its upper left.
    static func quartzRect(_ cocoa: CGRect, primaryTop: CGFloat) -> SIMD4<Float> {
        SIMD4(Float(cocoa.minX), Float(primaryTop - cocoa.maxY), Float(cocoa.width), Float(cocoa.height))
    }

    static func quartzPoint(_ cocoa: CGPoint, primaryTop: CGFloat) -> SIMD2<Float> {
        SIMD2(Float(cocoa.x), Float(primaryTop - cocoa.y))
    }

    static func drawableSize(points: CGSize, scale: CGFloat, quality: SnowQuality) -> CGSize {
        let factor = scale * (quality == .battery ? 0.5 : 1)
        return CGSize(width: max(1, (points.width * factor).rounded()),
                      height: max(1, (points.height * factor).rounded()))
    }
}
