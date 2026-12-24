import Foundation

/// A time span in seconds. The initializer always keeps start <= end.
struct TimeRange: Equatable, Codable, Sendable {
    var start: Double
    var end: Double

    init(start: Double, end: Double) {
        self.start = min(start, end)
        self.end = max(start, end)
    }

    var length: Double { end - start }
    var isEmpty: Bool { length <= 0.000_001 }

    func intersection(_ other: TimeRange) -> TimeRange? {
        let lower = max(start, other.start)
        let upper = min(end, other.end)
        guard upper - lower > 0.000_001 else { return nil }
        return TimeRange(start: lower, end: upper)
    }

    func contains(_ time: Double) -> Bool {
        time >= start && time < end
    }
}

/// A non-destructive view onto a slice of an AudioBuffer.
struct AudioClip: Identifiable, Equatable, Sendable {
    let id: UUID
    var name: String
    /// Position on the timeline, in seconds.
    var startTime: Double
    /// The full source audio. Trims and splits keep pointing at this buffer.
    var buffer: AudioBuffer
    /// Offset into `buffer` where this clip starts, in seconds.
    var sourceStart: Double
    /// Length of audio heard, in seconds.
    var duration: Double

    init(id: UUID = UUID(),
         name: String,
         startTime: Double,
         buffer: AudioBuffer,
         sourceStart: Double = 0,
         duration: Double? = nil) {
        let safeSourceStart = max(0, min(sourceStart, buffer.duration))
        let available = max(0, buffer.duration - safeSourceStart)
        let requested = duration ?? available
        self.id = id
        self.name = name
        self.startTime = max(0, startTime)
        self.buffer = buffer
        self.sourceStart = safeSourceStart
        self.duration = max(0, min(requested, available))
    }

    var endTime: Double { startTime + duration }
    var sourceEnd: Double { sourceStart + duration }
    var timeRange: TimeRange { TimeRange(start: startTime, end: endTime) }

    var isTrimmed: Bool {
        sourceStart > 0.000_5 || sourceEnd < buffer.duration - 0.000_5
    }
}

struct Track: Identifiable, Equatable, Sendable {
    let id: UUID
    var name: String
    var colorIndex: Int
    var isMuted: Bool
    var isSoloed: Bool
    /// Playback and export gain. 1.0 is unity.
    var gain: Float
    var clips: [AudioClip]

    init(id: UUID = UUID(),
         name: String,
         colorIndex: Int,
         isMuted: Bool = false,
         isSoloed: Bool = false,
         gain: Float = 1.0,
         clips: [AudioClip] = []) {
        self.id = id
        self.name = name
        self.colorIndex = colorIndex
        self.isMuted = isMuted
        self.isSoloed = isSoloed
        self.gain = gain
        self.clips = clips
    }
}

struct AudioProject: Equatable, Sendable {
    var title: String
    var sampleRate: Double
    var tracks: [Track]

    init(title: String = "Untitled Session",
         sampleRate: Double = 44_100,
         tracks: [Track] = []) {
        self.title = title
        self.sampleRate = sampleRate
        self.tracks = tracks
    }

    var duration: Double {
        tracks.flatMap(\.clips).map(\.endTime).max() ?? 0
    }

    var isEmpty: Bool {
        tracks.allSatisfy { $0.clips.isEmpty }
    }

    var clipCount: Int {
        tracks.reduce(0) { $0 + $1.clips.count }
    }
}

struct ClipboardPayload: Equatable, Sendable {
    var name: String
    var buffer: AudioBuffer
}

enum EditorMode: String, CaseIterable, Identifiable, Sendable {
    case select
    case move

    var id: String { rawValue }

    var title: String {
        switch self {
        case .select: return "Select"
        case .move: return "Move"
        }
    }

    var symbolName: String {
        switch self {
        case .select: return "cursorarrow"
        case .move: return "arrow.up.and.down.and.arrow.left.and.right"
        }
    }
}

enum AudioEffect: Equatable, Sendable {
    case amplify(decibels: Float)
    case normalize(targetPeak: Float)
    case fadeIn
    case fadeOut
    case reverse

    var title: String {
        switch self {
        case .amplify(let decibels):
            let sign = decibels >= 0 ? "+" : "−"
            let amount = abs(decibels)
            let formatted = amount == amount.rounded() ? String(format: "%.0f", amount) : String(format: "%.1f", amount)
            return "Amplify \(sign)\(formatted) dB"
        case .normalize:
            return "Normalize"
        case .fadeIn:
            return "Fade In"
        case .fadeOut:
            return "Fade Out"
        case .reverse:
            return "Reverse"
        }
    }
}

struct UndoEntry: Equatable, Sendable {
    var name: String
    var project: AudioProject
}
