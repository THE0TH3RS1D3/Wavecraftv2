import Foundation

/// Stereo, 32-bit float PCM held in memory.
/// Clips never mutate shared sample arrays in place; edits either change
/// timing metadata or clone the buffer first. That keeps undo snapshots cheap.
struct AudioBuffer: Identifiable, Equatable, Sendable {
    let id: UUID
    var left: [Float]
    var right: [Float]
    var sampleRate: Double

    init(id: UUID = UUID(), left: [Float], right: [Float], sampleRate: Double) {
        let count = max(left.count, right.count)
        var paddedLeft = left
        var paddedRight = right
        if paddedLeft.count < count {
            paddedLeft.append(contentsOf: [Float](repeating: 0, count: count - paddedLeft.count))
        }
        if paddedRight.count < count {
            paddedRight.append(contentsOf: [Float](repeating: 0, count: count - paddedRight.count))
        }
        if paddedLeft.count > count { paddedLeft.removeLast(paddedLeft.count - count) }
        if paddedRight.count > count { paddedRight.removeLast(paddedRight.count - count) }
        self.id = id
        self.left = paddedLeft
        self.right = paddedRight
        self.sampleRate = max(1, sampleRate)
    }

    var frameCount: Int { min(left.count, right.count) }
    var duration: Double { Double(frameCount) / sampleRate }
    var isEmpty: Bool { frameCount == 0 }

    /// Copies a range of frames. The result gets a new identity.
    func slice(from startFrame: Int, to endFrame: Int) -> AudioBuffer {
        let lower = max(0, min(startFrame, frameCount))
        let upper = max(lower, min(endFrame, frameCount))
        guard lower < upper else {
            return AudioBuffer(left: [], right: [], sampleRate: sampleRate)
        }
        return AudioBuffer(left: Array(left[lower..<upper]),
                           right: Array(right[lower..<upper]),
                           sampleRate: sampleRate)
    }

    /// Full copy with a new identity. Use before destructive processing.
    func duplicated() -> AudioBuffer {
        AudioBuffer(left: left, right: right, sampleRate: sampleRate)
    }

    static func silence(seconds: Double, sampleRate: Double) -> AudioBuffer {
        let frames = max(0, Int((max(0, seconds) * sampleRate).rounded()))
        let zeros = [Float](repeating: 0, count: frames)
        return AudioBuffer(left: zeros, right: zeros, sampleRate: sampleRate)
    }

    /// Clamps every sample to the valid -1...1 range.
    mutating func clampToUnitRange() {
        for index in left.indices { left[index] = max(-1, min(1, left[index])) }
        for index in right.indices { right[index] = max(-1, min(1, right[index])) }
    }
}
