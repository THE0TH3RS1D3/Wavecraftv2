import Foundation

/// A rendered stereo mix. Playback, export and cross-track clipboard copies
/// all use this same mix so what you hear is what you export.
struct Mixdown: Equatable, Sendable {
    var left: [Float]
    var right: [Float]
    var sampleRate: Double

    var frameCount: Int { min(left.count, right.count) }
    var duration: Double { Double(frameCount) / max(1, sampleRate) }
    var isEmpty: Bool { frameCount == 0 }

    static func silent(sampleRate: Double = 44_100) -> Mixdown {
        Mixdown(left: [], right: [], sampleRate: sampleRate)
    }
}

struct WaveformEnvelope: Equatable, Sendable {
    var left: [Float]
    var right: [Float]
}

enum AudioMath {
    /// Tracks that contribute to playback: solo wins over mute.
    static func audibleTracks(in project: AudioProject) -> [Track] {
        let hasSolo = project.tracks.contains { $0.isSoloed }
        if hasSolo {
            return project.tracks.filter(\.isSoloed)
        }
        return project.tracks.filter { !$0.isMuted }
    }

    /// Renders the audible tracks into one stereo buffer. If `range` is given,
    /// only that time span is rendered, starting at frame zero.
    static func render(project: AudioProject, range: TimeRange? = nil) -> Mixdown {
        let sampleRate = max(1, project.sampleRate)
        let projectEnd = project.duration
        let requestedStart = range?.start ?? 0
        let requestedEnd = range?.end ?? projectEnd
        let lower = max(0, requestedStart)
        let upper = min(projectEnd, requestedEnd)
        guard upper - lower > 0.000_001 else { return .silent(sampleRate: sampleRate) }

        let startFrame = Int((lower * sampleRate).rounded())
        let endFrame = Int((upper * sampleRate).rounded())
        let outputFrames = max(0, endFrame - startFrame)
        guard outputFrames > 0 else { return .silent(sampleRate: sampleRate) }

        var mixedLeft = [Float](repeating: 0, count: outputFrames)
        var mixedRight = [Float](repeating: 0, count: outputFrames)

        for track in audibleTracks(in: project) {
            let gain = max(0, track.gain)
            guard gain > 0 else { continue }
            for clip in track.clips {
                let source = clip.buffer
                let sourceRate = max(1, source.sampleRate)
                let sourceStart = max(0, Int((clip.sourceStart * sourceRate).rounded()))
                let clipStart = Int((clip.startTime * sampleRate).rounded())
                let clipEnd = Int((clip.endTime * sampleRate).rounded())
                let available = max(0, source.frameCount - sourceStart)
                let frames = min(max(0, clipEnd - clipStart), available)
                guard frames > 0 else { continue }

                let firstFrame = max(clipStart, startFrame)
                let lastFrame = min(clipStart + frames, startFrame + outputFrames)
                guard firstFrame < lastFrame else { continue }

                let sourceOffset = firstFrame - clipStart
                let destinationOffset = firstFrame - startFrame
                let count = lastFrame - firstFrame

                source.left.withUnsafeBufferPointer { leftPointer in
                    mixedLeft.withUnsafeMutableBufferPointer { destination in
                        for index in 0..<count {
                            destination[destinationOffset + index] += leftPointer[sourceStart + sourceOffset + index] * gain
                        }
                    }
                }
                source.right.withUnsafeBufferPointer { rightPointer in
                    mixedRight.withUnsafeMutableBufferPointer { destination in
                        for index in 0..<count {
                            destination[destinationOffset + index] += rightPointer[sourceStart + sourceOffset + index] * gain
                        }
                    }
                }
            }
        }

        for index in 0..<outputFrames {
            mixedLeft[index] = max(-1, min(1, mixedLeft[index]))
            mixedRight[index] = max(-1, min(1, mixedRight[index]))
        }
        return Mixdown(left: mixedLeft, right: mixedRight, sampleRate: sampleRate)
    }
}

enum WaveformMath {
    /// Peak-per-bucket envelope used by the timeline waveform view.
    static func envelope(left: [Float],
                         right: [Float],
                         startFrame: Int,
                         frameCount: Int,
                         buckets: Int) -> WaveformEnvelope {
        let bucketCount = max(0, buckets)
        guard bucketCount > 0 else { return WaveformEnvelope(left: [], right: []) }
        let total = min(left.count, right.count)
        let start = max(0, min(startFrame, total))
        let usable = max(0, min(frameCount, total - start))
        var peaksLeft = [Float](repeating: 0, count: bucketCount)
        var peaksRight = [Float](repeating: 0, count: bucketCount)
        guard usable > 0 else { return WaveformEnvelope(left: peaksLeft, right: peaksRight) }

        let samplesPerBucket = Double(usable) / Double(bucketCount)
        for bucket in 0..<bucketCount {
            let lower = start + Int(Double(bucket) * samplesPerBucket)
            let rawUpper = start + Int(Double(bucket + 1) * samplesPerBucket)
            let upper = min(start + usable, max(lower + 1, rawUpper))
            guard lower < upper, lower < start + usable else { continue }
            var peakLeft: Float = 0
            var peakRight: Float = 0
            for index in lower..<upper {
                let leftValue = abs(left[index])
                let rightValue = abs(right[index])
                if leftValue > peakLeft { peakLeft = leftValue }
                if rightValue > peakRight { peakRight = rightValue }
            }
            peaksLeft[bucket] = min(1, peakLeft)
            peaksRight[bucket] = min(1, peakRight)
        }
        return WaveformEnvelope(left: peaksLeft, right: peaksRight)
    }
}
