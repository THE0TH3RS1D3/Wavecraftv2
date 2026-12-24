import Foundation

enum Timecode {
    /// Formats seconds as m:ss.cc (or h:mm:ss.cc after one hour).
    static func display(_ seconds: Double, decimals: Int = 2) -> String {
        let digits = max(0, min(6, decimals))
        let value = seconds.isFinite ? max(0, seconds) : 0
        let scale = pow(10.0, Double(digits))
        let unitsPerSecond = Int(scale)
        let totalUnits = Int((value * scale).rounded())
        let wholeSeconds = totalUnits / unitsPerSecond
        let fraction = totalUnits % unitsPerSecond
        let secondsPart = wholeSeconds % 60
        let totalMinutes = wholeSeconds / 60

        let base: String
        if totalMinutes >= 60 {
            base = String(format: "%d:%02d:%02d", totalMinutes / 60, totalMinutes % 60, secondsPart)
        } else {
            base = String(format: "%d:%02d", totalMinutes, secondsPart)
        }
        guard digits > 0 else { return base }
        return base + "." + String(format: "%0\(digits)d", fraction)
    }

    static func range(_ range: TimeRange) -> String {
        "\(display(range.start)) – \(display(range.end))"
    }

    static func seconds(_ value: Double) -> String {
        String(format: "%.2f s", max(0, value))
    }
}
