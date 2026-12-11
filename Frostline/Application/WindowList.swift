import CoreGraphics
import Foundation

enum WindowList {
    static func read() -> [SnowWindow] {
        guard let rows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) as? [[String: Any]] else { return [] }
        let pid = ProcessInfo.processInfo.processIdentifier
        var windows: [SnowWindow] = []
        for row in rows {
            guard row[kCGWindowLayer as String] as? Int == 0,
                  row[kCGWindowOwnerPID as String] as? Int32 != pid,
                  (row[kCGWindowAlpha as String] as? Double ?? 1) >= 0.05,
                  let id = row[kCGWindowNumber as String] as? UInt32,
                  let bounds = row[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = bounds["X"], let y = bounds["Y"],
                  let width = bounds["Width"], let height = bounds["Height"],
                  width >= 120, height >= 60 else { continue }
            windows.append(SnowWindow(id: id, rect: SIMD4(Float(x), Float(y), Float(width), Float(height)), depth: 0))
        }
        let spacing = 0.65 / Float(max(1, windows.count - 1))
        for index in windows.indices { windows[index].depth = 0.15 + Float(index) * spacing }
        return windows
    }
}
