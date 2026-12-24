import CoreGraphics
import Foundation

enum TimelineMetrics {
    static let sidebarWidth: CGFloat = 86
    static let horizontalPadding: CGFloat = 8
    static let rowHeight: CGFloat = 92
    static let rowSpacing: CGFloat = 8
    static let rowPitch: CGFloat = 100
    static let rulerHeight: CGFloat = 36
    static let clipTop: CGFloat = 5
    static let clipHeight: CGFloat = 82
}

struct TimelineTick: Identifiable {
    let id: Int
    let time: Double
    let isMajor: Bool
    let label: String?
}

/// Chooses a readable ruler interval for the current zoom and lists the ticks.
enum TimelineTicks {
    static func majorStep(pixelsPerSecond: Double) -> Double {
        let candidates: [Double] = [0.1, 0.25, 0.5, 1, 2, 5, 10, 15, 30, 60, 120, 300, 600]
        for step in candidates where step * pixelsPerSecond >= 54 {
            return step
        }
        return 1_200
    }

    static func ticks(start: Double, end: Double, pixelsPerSecond: Double) -> [TimelineTick] {
        guard pixelsPerSecond > 0, end >= start else { return [] }
        let major = majorStep(pixelsPerSecond: pixelsPerSecond)
        let divisions: Int
        switch major {
        case 0.1, 0.25, 0.5, 2, 10, 30, 120, 600:
            divisions = 5
        default:
            divisions = 4
        }
        let minor = major / Double(divisions)
        let startIndex = max(0, Int(floor(start / minor)))
        let endIndex = max(startIndex, Int(ceil(end / minor)))
        guard endIndex - startIndex <= 2_000 else { return [] }

        let decimals = major >= 1 ? 0 : (major >= 0.5 ? 1 : 2)
        let visibleWidth = (end - start) * pixelsPerSecond
        var result: [TimelineTick] = []
        result.reserveCapacity(endIndex - startIndex + 1)

        for index in startIndex...endIndex {
            let time = Double(index) * minor
            let isMajor = index % divisions == 0
            let x = (time - start) * pixelsPerSecond
            guard x >= -80, x <= visibleWidth + 80 else { continue }
            result.append(TimelineTick(id: index,
                                       time: time,
                                       isMajor: isMajor,
                                       label: isMajor ? Timecode.display(time, decimals: decimals) : nil))
        }
        return result
    }
}
