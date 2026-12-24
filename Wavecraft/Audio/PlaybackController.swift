import AVFAudio
import AVFoundation
import Foundation
import Observation

enum PlaybackError: LocalizedError {
    case couldNotCreateBuffer

    var errorDescription: String? {
        switch self {
        case .couldNotCreateBuffer:
            return "Playback could not start because memory for the audio buffer was not available."
        }
    }
}

/// Plays a pre-rendered Mixdown through AVAudioEngine. The player node receives
/// exactly the frames to play, which makes seeking, looping and pause exact.
@MainActor
@Observable
final class PlaybackController {
    var isPlaying = false
    var loopEnabled = false
    var playhead: Double = 0

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private let player = AVAudioPlayerNode()
    @ObservationIgnored private var isConfigured = false
    @ObservationIgnored private var scheduledBuffer: AVAudioPCMBuffer?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var scheduledStartTime: Double = 0
    @ObservationIgnored private var scheduledEndTime: Double = 0
    @ObservationIgnored private var activeLoopRange: TimeRange?

    init() {}

    /// Starts playback of `mix`. With a loop range the player repeats that
    /// slice; otherwise it plays from `time` to the end of the mix.
    func play(mix: Mixdown, from time: Double, loopRange: TimeRange?) throws {
        guard mix.frameCount > 0 else { return }

        do {
            try prepareEngine()
        } catch {
            isPlaying = false
            throw error
        }

        let rate = max(1, mix.sampleRate)
        let totalFrames = mix.frameCount
        var effectiveLoop: TimeRange?
        if let loopRange {
            let startFrame = max(0, min(totalFrames - 1, Int((loopRange.start * rate).rounded())))
            let endFrame = max(startFrame + 1, min(totalFrames, Int((loopRange.end * rate).rounded())))
            if endFrame - startFrame >= 8 {
                effectiveLoop = TimeRange(start: Double(startFrame) / rate, end: Double(endFrame) / rate)
            }
        }

        let startFrame: Int
        let endFrame: Int
        if let loop = effectiveLoop {
            startFrame = max(0, min(totalFrames - 1, Int((loop.start * rate).rounded())))
            endFrame = max(startFrame + 1, min(totalFrames, Int((loop.end * rate).rounded())))
        } else {
            var requested = max(0, min(totalFrames, Int((time * rate).rounded())))
            if requested >= totalFrames - 1 { requested = 0 }
            startFrame = requested
            endFrame = totalFrames
        }

        guard let pcm = Self.makePCMBuffer(mix: mix, startFrame: startFrame, endFrame: endFrame) else {
            throw PlaybackError.couldNotCreateBuffer
        }

        generation += 1
        let currentGeneration = generation
        player.stop()

        scheduledBuffer = pcm
        scheduledStartTime = Double(startFrame) / rate
        scheduledEndTime = Double(endFrame) / rate
        activeLoopRange = effectiveLoop
        playhead = scheduledStartTime

        let options: AVAudioPlayerNodeBufferOptions = effectiveLoop == nil ? [.interrupts] : [.loops, .interrupts]
        player.scheduleBuffer(pcm, at: nil, options: options) { [weak self] in
            Task { @MainActor [weak self] in
                self?.bufferFinished(generation: currentGeneration)
            }
        }
        player.play()
        isPlaying = true
    }

    /// Stops the player and keeps the current audible position in `playhead`.
    func pause() {
        guard isPlaying else { return }
        if let current = computedPlayhead() {
            playhead = current
        }
        generation += 1
        player.stop()
        scheduledBuffer = nil
        activeLoopRange = nil
        isPlaying = false
    }

    /// Called often (about 30 times a second) by the editor screen.
    func tick() {
        guard isPlaying, let current = computedPlayhead() else { return }
        playhead = current
    }

    // MARK: - Private

    private func prepareEngine() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [])
        try? session.setPreferredSampleRate(AudioFileIO.sampleRate)
        try session.setActive(true)

        if !isConfigured {
            engine.attach(player)
            guard let format = AudioFileIO.stereoFormat() else {
                throw PlaybackError.couldNotCreateBuffer
            }
            engine.connect(player, to: engine.mainMixerNode, format: format)
            engine.mainMixerNode.outputVolume = 1
            engine.prepare()
            isConfigured = true
        }
        if !engine.isRunning {
            try engine.start()
        }
    }

    private func bufferFinished(generation finishedGeneration: Int) {
        guard finishedGeneration == generation, isPlaying, activeLoopRange == nil else { return }
        isPlaying = false
        playhead = scheduledEndTime
        scheduledBuffer = nil
    }

    private func computedPlayhead() -> Double? {
        guard isPlaying,
              let nodeTime = player.lastRenderTime,
              nodeTime.isSampleTimeValid,
              let playerTime = player.playerTime(forNodeTime: nodeTime),
              playerTime.isSampleTimeValid,
              playerTime.sampleRate > 0 else { return nil }

        let elapsed = max(0, Double(playerTime.sampleTime) / playerTime.sampleRate)
        if let loop = activeLoopRange, loop.length > 0 {
            let offset = elapsed.truncatingRemainder(dividingBy: loop.length)
            return loop.start + max(0, offset)
        }
        return min(scheduledEndTime, scheduledStartTime + elapsed)
    }

    private static func makePCMBuffer(mix: Mixdown, startFrame: Int, endFrame: Int) -> AVAudioPCMBuffer? {
        let count = endFrame - startFrame
        guard count > 0,
              startFrame >= 0,
              endFrame <= mix.frameCount,
              let format = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                         sampleRate: mix.sampleRate,
                                         channels: 2,
                                         interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
              let channels = buffer.floatChannelData else { return nil }

        buffer.frameLength = AVAudioFrameCount(count)
        mix.left.withUnsafeBufferPointer { pointer in
            if let base = pointer.baseAddress {
                channels[0].update(from: base.advanced(by: startFrame), count: count)
            }
        }
        mix.right.withUnsafeBufferPointer { pointer in
            if let base = pointer.baseAddress {
                channels[1].update(from: base.advanced(by: startFrame), count: count)
            }
        }
        return buffer
    }
}
