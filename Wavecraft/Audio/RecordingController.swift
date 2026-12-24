import AVFAudio
import AVFoundation
import Foundation
import Observation

enum RecordingError: LocalizedError {
    case permissionDenied
    case couldNotStart

    var errorDescription: String? {
        switch self {
        case .permissionDenied:
            return "Microphone access is off. Allow it in Settings › Wavecraft › Microphone to record audio."
        case .couldNotStart:
            return "The microphone could not start recording."
        }
    }
}

/// Records microphone audio to a temporary WAV file. The file is imported as
/// a normal clip when recording stops.
@MainActor
@Observable
final class RecordingController {
    var isRecording = false

    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var fileURL: URL?

    var elapsed: Double {
        recorder?.currentTime ?? 0
    }

    func start() async throws {
        guard !isRecording else { return }

        let granted = await Self.requestPermission()
        guard granted else { throw RecordingError.permissionDenied }

        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord,
                                mode: .default,
                                options: [.defaultToSpeaker, .allowBluetoothA2DP])
        try? session.setPreferredSampleRate(AudioFileIO.sampleRate)
        try session.setActive(true)

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("wavecraft-recording-\(UUID().uuidString).wav")
        // Record mono: it works on every iPhone microphone route. The importer
        // converts the temporary WAV to the editor's stereo format.
        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: AudioFileIO.sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]

        do {
            let audioRecorder = try AVAudioRecorder(url: url, settings: settings)
            guard audioRecorder.prepareToRecord(), audioRecorder.record() else {
                throw RecordingError.couldNotStart
            }
            recorder = audioRecorder
            fileURL = url
            isRecording = true
        } catch let error as RecordingError {
            throw error
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw RecordingError.couldNotStart
        }
    }

    /// Stops recording and hands back the temporary WAV file.
    func stop() -> URL? {
        guard let recorder else { return nil }
        recorder.stop()
        self.recorder = nil
        isRecording = false
        let finishedURL = fileURL
        fileURL = nil
        return finishedURL
    }

    private static func requestPermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }
}
