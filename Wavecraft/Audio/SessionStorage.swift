import AVFAudio
import AVFoundation
import Foundation

/// Session autosave storage. A small JSON manifest lives beside a Media folder
/// of float32 CAF files named after each buffer's stable UUID.
enum SessionStorage {
    static var rootDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Wavecraft", isDirectory: true)
    }

    static var mediaDirectory: URL {
        rootDirectory.appendingPathComponent("Media", isDirectory: true)
    }

    static var manifestURL: URL {
        rootDirectory.appendingPathComponent("session.json")
    }

    /// Loads the last autosaved session. Returns nil on first launch or when
    /// the manifest cannot be decoded.
    static func load() -> AudioProject? {
        guard let data = try? Data(contentsOf: manifestURL),
              let manifest = try? JSONDecoder().decode(SessionManifest.self, from: data) else {
            return nil
        }

        var buffers: [UUID: AudioBuffer] = [:]
        for track in manifest.tracks {
            for clip in track.clips where buffers[clip.bufferID] == nil {
                let url = mediaDirectory.appendingPathComponent("\(clip.bufferID.uuidString).caf")
                if let loaded = try? AudioFileIO.readInternal(url: url, id: clip.bufferID) {
                    buffers[clip.bufferID] = loaded
                }
            }
        }
        return manifest.rehydrate(buffers: buffers)
    }
}

/// Serializes writes so quick edits cannot race each other on disk.
actor SessionWriter {
    static let shared = SessionWriter()

    func save(_ project: AudioProject) throws {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: SessionStorage.mediaDirectory, withIntermediateDirectories: true)

        let manifest = SessionManifest(project: project)
        var referencedBufferIDs = Set<UUID>()

        for track in project.tracks {
            for clip in track.clips {
                let bufferID = clip.buffer.id
                guard referencedBufferIDs.insert(bufferID).inserted else { continue }
                let destination = SessionStorage.mediaDirectory.appendingPathComponent("\(bufferID.uuidString).caf")
                guard !fileManager.fileExists(atPath: destination.path) else { continue }

                // Write to a temporary CAF first, then move it into place so a
                // cancelled or failed save never leaves a partial media file.
                let temporary = SessionStorage.mediaDirectory
                    .appendingPathComponent("pending-\(UUID().uuidString).caf")
                do {
                    try AudioFileIO.writeInternal(clip.buffer, to: temporary)
                    if fileManager.fileExists(atPath: destination.path) {
                        try fileManager.removeItem(at: destination)
                    }
                    try fileManager.moveItem(at: temporary, to: destination)
                } catch {
                    try? fileManager.removeItem(at: temporary)
                    throw error
                }
            }
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(manifest)
        try data.write(to: SessionStorage.manifestURL, options: .atomic)

        // Remove media from deleted clips and old takes.
        let files = (try? fileManager.contentsOfDirectory(at: SessionStorage.mediaDirectory,
                                                          includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "caf" {
            let name = file.deletingPathExtension().lastPathComponent
            if let bufferID = UUID(uuidString: name), !referencedBufferIDs.contains(bufferID) {
                try? fileManager.removeItem(at: file)
            }
        }
    }
}

/// Writes the audible project mix to a shareable WAV file in Documents.
enum ExportService {
    static func exportMix(_ project: AudioProject) throws -> URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let exports = documents.appendingPathComponent("Exports", isDirectory: true)
        try FileManager.default.createDirectory(at: exports, withIntermediateDirectories: true)
        let destination = exports.appendingPathComponent("Wavecraft Mix.wav")
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try AudioFileIO.exportWAV(project: project, to: destination)
        return destination
    }
}
