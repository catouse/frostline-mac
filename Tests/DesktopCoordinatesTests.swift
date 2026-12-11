import XCTest
@testable import FrostlineCore

final class DesktopCoordinatesTests: XCTestCase {
    func testMixedScaleAndScreensAboveAndLeftUseLogicalPoints() {
        let secondary = CGRect(x: -1440, y: 300, width: 1440, height: 900)
        XCTAssertEqual(DesktopCoordinates.quartzRect(secondary, primaryTop: 982), SIMD4(-1440, -218, 1440, 900))
        let pointer = DesktopCoordinates.quartzPoint(CGPoint(x: -12, y: 1100), primaryTop: 982)
        XCTAssertEqual(pointer, SIMD2(-12, -118))
        XCTAssertEqual(DesktopCoordinates.drawableSize(points: secondary.size, scale: 1, quality: .balanced), secondary.size)
        XCTAssertEqual(DesktopCoordinates.drawableSize(points: secondary.size, scale: 2, quality: .balanced),
                       CGSize(width: 2880, height: 1800))
        XCTAssertEqual(DesktopCoordinates.drawableSize(points: secondary.size, scale: 2, quality: .battery), secondary.size)
    }
}
