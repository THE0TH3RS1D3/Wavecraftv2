import AVFAudio
import AVFoundation
import Foundation

enum AudioFileError: LocalizedError {
    case unreadable(String)
    case empty(String)
    case conversionFailed(String)
    case exportEmpty

    var errorDescription: String? {
        switch self {
        case .unreadable(let name):
            return "“\(name)” is not an audio file this device can read."
        case .empty(let name):
            return "“\(name)” contains no audio."
        case .conversionFailed(let name):
            return "Could not convert “\(name)” for editing."
        case .exportEmpty:
            return "There is no audio to export yet."
        }
    }
}

/// All disk audio I/O. Imported files are converted to 44.1 kHz stereo float;
/// internal session media is stored as 32-bit float CAF; exports are 16-bit WAV.
enum AudioFileIO {
    static let sampleRate: Double = 44_100

    static func stereoFormat(sampleRate: Double = AudioFileIO.sampleRate) -> AVAudioFormat? {
        AVAudioFormat(commonFormat: .pcmFormatFloat32,
                      sampleRate: sampleRate,
                      channels: 2,
                      interleaved: false)
    }

    // MARK: - Import

    /// Decodes any AVAudioFile-supported audio into the editor's stereo format.
    static func load(url: URL) throws -> AudioBuffer {
        let name = url.lastPathComponent
        let file: AVAudioFile
        do {
            file = try AVAudioFile(forReading: url)
        } catch {
            throw AudioFileError.unreadable(name)
        }

        let length = file.length
        guard length > 0, length <= AVAudioFramePosition(UInt32.max) else {
            throw AudioFileError.empty(name)
        }
        let sourceFormat = file.processingFormat
        guard let source = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: AVAudioFrameCount(length)) else {
            throw AudioFileError.conversionFailed(name)
        }
        do {
            try file.read(into: source)
        } catch {
            throw AudioFileError.unreadable(name)
        }
        guard source.frameLength > 0 else { throw AudioFileError.empty(name) }

        guard let targetFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                               sampleRate: sampleRate,
                                               channels: 2,
                                               interleaved: false) else {
            throw AudioFileError.conversionFailed(name)
        }

        if abs(file.processingFormat.sampleRate - sampleRate) < 0.5,
           file.processingFormat.channelCount == 2,
           let channels = source.floatChannelData {
            let frames = Int(source.frameLength)
            let left = Array(UnsafeBufferPointer(start: channels[0], count: frames))
            let right = Array(UnsafeBufferPointer(start: channels[1], count: frames))
            return AudioBuffer(left: left, right: right, sampleRate: sampleRate)
        }

        guard let converter = AVAudioConverter(from: file.processingFormat, to: targetFormat) else {
            throw AudioFileError.conversionFailed(name)
        }
        let ratio = sampleRate / max(1, file.processingFormat.sampleRate)
        let capacity = AVAudioFrameCount((Double(source.frameLength) * ratio).rounded(.up)) + 4_096
        guard let output = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else {
            throw AudioFileError.conversionFailed(name)
        }

        var suppliedInput = false
        var conversionError: NSError?
        let status = converter.convert(to: output, error: &conversionError) { _, inputStatus in
            if suppliedInput {
                inputStatus.pointee = .endOfStream
                return nil
            }
            suppliedInput = true
            inputStatus.pointee = .haveData
            return source
        }
        if let conversionError { throw conversionError }
        guard status != .error else { throw AudioFileError.conversionFailed(name) }
        guard output.frameLength > 0, let channels = output.floatChannelData else {
            throw AudioFileError.empty(name)
        }

        let frames = Int(output.frameLength)
        let left = Array(UnsafeBufferPointer(start: channels[0], count: frames))
        let right = Array(UnsafeBufferPointer(start: channels[1], count: frames))
        return AudioBuffer(left: left, right: right, sampleRate: sampleRate)
    }

    // MARK: - Session media

    /// Writes a float32 CAF used by autosave.
    static func writeInternal(_ buffer: AudioBuffer, to url: URL) throws {
        guard !buffer.isEmpty else { throw AudioFileError.empty(url.lastPathComponent) }
        guard let format = stereoFormat(sampleRate: buffer.sampleRate) else {
            throw AudioFileError.conversionFailed(url.lastPathComponent)
        }
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: buffer.sampleRate,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        let file = try AVAudioFile(forWriting: url,
                                   settings: settings,
                                   commonFormat: .pcmFormatFloat32,
                                   interleaved: false)
        try writeChunks(buffer, to: file, format: format)
    }

    /// Reads a saved float32 CAF and restores the buffer's stable identity.
    static func readInternal(url: URL, id: UUID) throws -> AudioBuffer {
        let loaded = try load(url: url)
        return AudioBuffer(id: id, left: loaded.left, right: loaded.right, sampleRate: loaded.sampleRate)
    }

    // MARK: - Export

    /// Renders the audible project mix to a 16-bit stereo WAV.
    static func exportWAV(project: AudioProject, to url: URL) throws {
        let mix = AudioMath.render(project: project)
        guard !mix.isEmpty else { throw AudioFileError.exportEmpty }
        guard let format = stereoFormat(sampleRate: mix.sampleRate) else {
            throw AudioFileError.conversionFailed(url.lastPathComponent)
        }
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: mix.sampleRate,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        let file = try AVAudioFile(forWriting: url,
                                   settings: settings,
                                   commonFormat: .pcmFormatFloat32,
                                   interleaved: false)
        let buffer = AudioBuffer(left: mix.left, right: mix.right, sampleRate: mix.sampleRate)
        try writeChunks(buffer, to: file, format: format)
    }

    // MARK: - Helpers

    private static func writeChunks(_ buffer: AudioBuffer, to file: AVAudioFile, format: AVAudioFormat) throws {
        let frames = buffer.frameCount
        let chunkSize = 32_768
        var start = 0
        while start < frames {
            let count = min(chunkSize, frames - start)
            guard let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
                  let channels = pcm.floatChannelData else {
                throw AudioFileError.conversionFailed("PCM buffer")
            }
            pcm.frameLength = AVAudioFrameCount(count)
            buffer.left.withUnsafeBufferPointer { pointer in
                if let base = pointer.baseAddress {
                    channels[0].update(from: base.advanced(by: start), count: count)
                }
            }
            buffer.right.withUnsafeBufferPointer { pointer in
                if let base = pointer.baseAddress {
                    channels[1].update(from: base.advanced(by: start), count: count)
                }
            }
            try file.write(from: pcm)
            start += count
        }
    }
}
