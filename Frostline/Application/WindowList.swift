import CoreGraphics
import Foundation

enum WindowList {
    static func read() -> [SnowWindow] {
        guard let rows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) else { return [] }
        let pid = ProcessInfo.processInfo.processIdentifier
        var windows: [SnowWindow] = []
        // Query the native dictionaries so rejected rows never bridge their unused metadata.
        for case let row as NSDictionary in rows as NSArray {
            guard row[kCGWindowLayer] as? Int == 0,
                  row[kCGWindowOwnerPID] as? Int32 != pid,
                  (row[kCGWindowAlpha] as? Double ?? 1) >= 0.05,
                  let id = row[kCGWindowNumber] as? UInt32,
                  let bounds = row[kCGWindowBounds] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds),
                  rect.size.width >= 120, rect.size.height >= 60 else { continue }
            let geometry = SIMD4(Float(rect.origin.x), Float(rect.origin.y), Float(rect.size.width), Float(rect.size.height))
            windows.append(SnowWindow(id: id, rect: geometry, depth: 0))
        }
        let spacing = 0.65 / Float(max(1, windows.count - 1))
        for index in windows.indices { windows[index].depth = 0.15 + Float(index) * spacing }
        return windows
    }
}
