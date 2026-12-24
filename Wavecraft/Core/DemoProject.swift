import Foundation

/// A small original demo song, synthesised sample by sample. Nothing is
/// bundled or copied from another project, so the first launch has real audio
/// to play, drag, trim and crop immediately.
enum DemoProject {
    private static let sampleRate = 44_100.0
    private static let barDuration = 2.0
    private static let eighthDuration = 0.25
    private static let totalBars = 8

    /// Bass roots in MIDI: A2, F2, C3, G2.
    private static let bassRoots: [Int] = [45, 41, 48, 43]
    /// Four-note voicings for Am, F, C and G.
    private static let chordVoicings: [[Int]] = [
        [57, 60, 64, 69],
        [53, 57, 60, 65],
        [52, 55, 60, 64],
        [50, 55, 59, 62]
    ]
    private static let leadPhrases: [[Int]] = [
        [76, 74, 72, 69, 72, 74, 76, 79],
        [69, 72, 77, 76, 74, 72, 69, 72],
        [76, 79, 76, 74, 72, 74, 76, 72],
        [74, 71, 74, 79, 76, 74, 71, 74]
    ]

    static func make() -> AudioProject {
        let drums = Track(name: "Drums", colorIndex: 0, clips: [
            AudioClip(name: "Drums A", startTime: 0, buffer: makeDrums(startBar: 0, bars: 4)),
            AudioClip(name: "Drums B", startTime: 8, buffer: makeDrums(startBar: 4, bars: 4))
        ])
        let bass = Track(name: "Bass", colorIndex: 1, clips: [
            AudioClip(name: "Bass A", startTime: 0, buffer: makeBass(startBar: 0, bars: 4)),
            AudioClip(name: "Bass B", startTime: 8, buffer: makeBass(startBar: 4, bars: 4))
        ])
        let chords = Track(name: "Chords", colorIndex: 2, clips: [
            AudioClip(name: "Chords A", startTime: 0, buffer: makeChords(startBar: 0, bars: 4)),
            AudioClip(name: "Chords B", startTime: 8, buffer: makeChords(startBar: 4, bars: 4))
        ])
        let lead = Track(name: "Lead", colorIndex: 3, clips: [
            AudioClip(name: "Lead A", startTime: 4, buffer: makeLead(startBar: 2, bars: 2)),
            AudioClip(name: "Lead B", startTime: 12, buffer: makeLead(startBar: 6, bars: 2))
        ])
        return AudioProject(title: "Sunset Drive Demo",
                            sampleRate: sampleRate,
                            tracks: [drums, bass, chords, lead])
    }

    // MARK: - Drums

    private static func makeDrums(startBar: Int, bars: Int) -> AudioBuffer {
        let duration = Double(bars) * barDuration
        let frameCount = Int((duration * sampleRate).rounded())
        var left = [Float](repeating: 0, count: frameCount)
        var right = [Float](repeating: 0, count: frameCount)
        var random = LinearCongruential(state: 0xD00D_51A7)

        for localBar in 0..<bars {
            let absoluteBar = startBar + localBar
            let barStart = Double(localBar) * barDuration
            let secondHalf = absoluteBar >= 4

            for step in 0..<16 {
                let time = barStart + Double(step) * 0.125

                if step == 0 || step == 8 || step == 10 || (secondHalf && step == 14 && absoluteBar % 2 == 1) {
                    addKick(left: &left, right: &right, at: time, gain: step == 0 ? 0.82 : 0.70)
                }
                if step == 4 || step == 12 {
                    addSnare(left: &left, right: &right, at: time, gain: 0.36, random: &random)
                }
                if step % 2 == 0 {
                    let open = step == 14 && absoluteBar % 4 == 3
                    let gain: Float = step % 4 == 0 ? 0.20 : 0.13
                    addHat(left: &left, right: &right, at: time, gain: gain, open: open, pan: 0.58, random: &random)
                } else if secondHalf && (step == 7 || step == 15) {
                    addHat(left: &left, right: &right, at: time, gain: 0.07, open: false, pan: 0.62, random: &random)
                }
            }
        }
        return finishedBuffer(left: left, right: right)
    }

    private static func addKick(left: inout [Float], right: inout [Float], at time: Double, gain: Float) {
        let start = Int((time * sampleRate).rounded())
        let total = min(left.count, right.count)
        guard start >= 0, start < total else { return }
        let length = min(Int((0.40 * sampleRate).rounded()), total - start)
        let baseFrequency = 45.0
        let sweep = 110.0
        let sweepDecay = 26.0

        for offset in 0..<length {
            let t = Double(offset) / sampleRate
            let phase = 2 * Double.pi * (baseFrequency * t + (sweep / sweepDecay) * (1 - exp(-sweepDecay * t)))
            let attack = min(1, t / 0.003)
            let body = sin(phase) * exp(-t * 10) * attack
            let click = sin(2 * Double.pi * 1_600 * t) * exp(-t * 220) * 0.16 * attack
            let value = Float(body + click) * gain
            left[start + offset] += value
            right[start + offset] += value
        }
    }

    private static func addSnare(left: inout [Float],
                                 right: inout [Float],
                                 at time: Double,
                                 gain: Float,
                                 random: inout LinearCongruential) {
        let start = Int((time * sampleRate).rounded())
        let total = min(left.count, right.count)
        guard start >= 0, start < total else { return }
        let length = min(Int((0.26 * sampleRate).rounded()), total - start)
        var previousNoise: Float = 0

        for offset in 0..<length {
            let t = Double(offset) / sampleRate
            let attack = Float(min(1, t / 0.002))
            let noise = random.signed()
            let bright = noise - previousNoise * 0.55
            previousNoise = noise
            let body = bright * Float(exp(-t * 21)) * 0.95
            let tone = Float(sin(2 * Double.pi * 186 * t) * exp(-t * 29)) * 0.55
            let value = (body + tone) * attack * gain
            left[start + offset] += value * 0.94
            right[start + offset] += value
        }
    }

    private static func addHat(left: inout [Float],
                               right: inout [Float],
                               at time: Double,
                               gain: Float,
                               open: Bool,
                               pan: Float,
                               random: inout LinearCongruential) {
        let start = Int((time * sampleRate).rounded())
        let total = min(left.count, right.count)
        guard start >= 0, start < total else { return }
        let length = min(Int(((open ? 0.28 : 0.085) * sampleRate).rounded()), total - start)
        let decay = open ? 27.0 : 88.0
        var previousNoise: Float = 0

        for offset in 0..<length {
            let t = Double(offset) / sampleRate
            let noise = random.signed()
            let highPassed = noise - previousNoise
            previousNoise = noise
            let envelope = Float(exp(-t * decay) * min(1, t / 0.001))
            let value = highPassed * envelope * gain * 0.72
            left[start + offset] += value * (1 - pan) * 1.35
            right[start + offset] += value * pan * 1.35
        }
    }

    // MARK: - Bass

    private static func makeBass(startBar: Int, bars: Int) -> AudioBuffer {
        let duration = Double(bars) * barDuration
        let frameCount = Int((duration * sampleRate).rounded())
        var left = [Float](repeating: 0, count: frameCount)
        var right = left

        let pattern: [(step: Int, semitone: Int, length: Double)] = [
            (0, 0, 0.44), (2, 0, 0.20), (3, 0, 0.42),
            (4, 7, 0.44), (6, 0, 0.20), (7, 12, 0.20)
        ]

        for localBar in 0..<bars {
            let absoluteBar = startBar + localBar
            let root = bassRoots[absoluteBar % 4]
            let barStart = Double(localBar) * barDuration
            for event in pattern {
                let midi = root + event.semitone + (absoluteBar >= 4 && event.step == 3 ? 7 : 0)
                let frequency = midiToFrequency(midi)
                let time = barStart + Double(event.step) * eighthDuration
                addBassNote(left: &left, right: &right,
                            at: time,
                            frequency: frequency,
                            duration: event.length,
                            gain: event.step == 0 ? 0.40 : 0.34)
            }
        }
        return finishedBuffer(left: left, right: right)
    }

    private static func addBassNote(left: inout [Float],
                                    right: inout [Float],
                                    at time: Double,
                                    frequency: Double,
                                    duration: Double,
                                    gain: Float) {
        let start = Int((time * sampleRate).rounded())
        let total = min(left.count, right.count)
        guard start >= 0, start < total else { return }
        let length = min(Int((duration * sampleRate).rounded()), total - start)

        for offset in 0..<length {
            let t = Double(offset) / sampleRate
            let attack = Float(min(1, t / 0.006))
            let remaining = duration - t
            let release = Float(min(1, max(0, remaining) / 0.022))
            let decay = Float(exp(-t * 2.2))
            let phase = 2 * Double.pi * frequency * t
            let wave = sin(phase) + 0.30 * sin(2 * phase) + 0.12 * sin(3 * phase)
            let value = Float(wave) * attack * release * decay * gain
            left[start + offset] += value
            right[start + offset] += value
        }
    }

    // MARK: - Chords

    private static func makeChords(startBar: Int, bars: Int) -> AudioBuffer {
        let duration = Double(bars) * barDuration
        let frameCount = Int((duration * sampleRate).rounded())
        var left = [Float](repeating: 0, count: frameCount)
        var right = left
        let arpeggioPattern = [0, 1, 2, 3, 2, 1, 2, 3]

        for localBar in 0..<bars {
            let absoluteBar = startBar + localBar
            let chordIndex = absoluteBar % 4
            let voicing = chordVoicings[chordIndex]
            let barStart = Double(localBar) * barDuration

            for (noteIndex, midi) in voicing.enumerated() {
                let pans: [Float] = [0.32, 0.68, 0.42, 0.58]
                addPad(left: &left, right: &right,
                       at: barStart,
                       frequency: midiToFrequency(midi),
                       duration: barDuration * 0.98,
                       gain: 0.055,
                       pan: pans[noteIndex % pans.count])
            }

            for step in 0..<8 {
                let midi = voicing[arpeggioPattern[step]] + 12
                let pan: Float = step % 2 == 0 ? 0.34 : 0.66
                let gain: Float = (step == 0 || step == 4) ? 0.095 : 0.072
                addKeyPluck(left: &left, right: &right,
                            at: barStart + Double(step) * eighthDuration,
                            frequency: midiToFrequency(midi),
                            duration: 0.62,
                            gain: gain,
                            pan: pan)
            }
        }
        return finishedBuffer(left: left, right: right)
    }

    private static func addPad(left: inout [Float],
                               right: inout [Float],
                               at time: Double,
                               frequency: Double,
                               duration: Double,
                               gain: Float,
                               pan: Float) {
        let start = Int((time * sampleRate).rounded())
        let total = min(left.count, right.count)
        guard start >= 0, start < total else { return }
        let length = min(Int((duration * sampleRate).rounded()), total - start)

        for offset in 0..<length {
            let t = Double(offset) / sampleRate
            let attack = Float(min(1, t / 0.28))
            let release = Float(min(1, max(0, duration - t) / 0.35))
            let phase = 2 * Double.pi * frequency * t
            let wave = sin(phase) + 0.20 * sin(2 * phase) + 0.07 * sin(3 * phase)
            let value = Float(wave) * attack * release * gain
            left[start + offset] += value * (1 - pan) * 1.4
            right[start + offset] += value * pan * 1.4
        }
    }

    private static func addKeyPluck(left: inout [Float],
                                    right: inout [Float],
                                    at time: Double,
                                    frequency: Double,
                                    duration: Double,
                                    gain: Float,
                                    pan: Float) {
        let start = Int((time * sampleRate).rounded())
        let total = min(left.count, right.count)
        guard start >= 0, start < total else { return }
        let length = min(Int((duration * sampleRate).rounded()), total - start)

        for offset in 0..<length {
            let t = Double(offset) / sampleRate
            let attack = Float(min(1, t / 0.004))
            let release = Float(min(1, max(0, duration - t) / 0.04))
            let decay = Float(exp(-t * 5.0))
            let phase = 2 * Double.pi * frequency * t
            let bell = sin(phase) + 0.28 * sin(2 * phase) * exp(-t * 8) + 0.09 * sin(3 * phase) * exp(-t * 12)
            let value = Float(bell) * attack * release * decay * gain
            left[start + offset] += value * (1 - pan) * 1.35
            right[start + offset] += value * pan * 1.35
        }
    }

    // MARK: - Lead

    private static func makeLead(startBar: Int, bars: Int) -> AudioBuffer {
        let duration = Double(bars) * barDuration
        let frameCount = Int((duration * sampleRate).rounded())
        var left = [Float](repeating: 0, count: frameCount)
        var right = left

        for localBar in 0..<bars {
            let absoluteBar = startBar + localBar
            let phrase = leadPhrases[absoluteBar % 4]
            let barStart = Double(localBar) * barDuration
            let secondHalf = absoluteBar >= 4

            for step in 0..<8 {
                var midi = phrase[step]
                if step == 7 && secondHalf { midi += 2 }
                let noteDuration = step == 7 ? 0.46 : 0.225
                let gain: Float = step % 4 == 0 ? 0.165 : 0.135
                addLeadNote(left: &left, right: &right,
                            at: barStart + Double(step) * eighthDuration,
                            frequency: midiToFrequency(midi),
                            duration: noteDuration,
                            gain: gain)
            }
        }
        return finishedBuffer(left: left, right: right)
    }

    private static func addLeadNote(left: inout [Float],
                                    right: inout [Float],
                                    at time: Double,
                                    frequency: Double,
                                    duration: Double,
                                    gain: Float) {
        let start = Int((time * sampleRate).rounded())
        let total = min(left.count, right.count)
        guard start >= 0, start < total else { return }
        let length = min(Int((duration * sampleRate).rounded()), total - start)
        let deltaTime = 1.0 / sampleRate
        var phase = 0.0

        for offset in 0..<length {
            let t = Double(offset) / sampleRate
            let vibratoDepth = 0.0035 * min(1, t / 0.16)
            let instantaneous = frequency * (1 + vibratoDepth * sin(2 * Double.pi * 5.2 * t))
            phase += 2 * Double.pi * instantaneous * deltaTime
            let attack = Float(min(1, t / 0.014))
            let release = Float(min(1, max(0, duration - t) / 0.035))
            let decay = Float(exp(-t * 3.0))
            let wave = sin(phase) + 0.22 * sin(2 * phase) * exp(-t * 5) + 0.07 * sin(3 * phase) * exp(-t * 9)
            let value = Float(wave) * attack * release * decay * gain
            left[start + offset] += value * 0.88
            right[start + offset] += value
        }
    }

    // MARK: - Utilities

    private static func midiToFrequency(_ midi: Int) -> Double {
        440.0 * pow(2.0, Double(midi - 69) / 12.0)
    }

    private static func finishedBuffer(left: [Float], right: [Float]) -> AudioBuffer {
        var buffer = AudioBuffer(left: left, right: right, sampleRate: sampleRate)
        buffer.clampToUnitRange()
        return buffer
    }

    private struct LinearCongruential {
        var state: UInt64

        mutating func signed() -> Float {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let value = (state >> 40) & 0x00FF_FFFF
            return (Float(value) / Float(0x00FF_FFFF)) * 2 - 1
        }
    }
}
