import Foundation

/// JSON-safe description of a session. Sample data is stored separately in
/// Media/<buffer-id>.caf so autosave stays fast and files stay small.
struct SessionManifest: Codable, Equatable, Sendable {
    static let currentVersion = 1

    struct TrackManifest: Codable, Equatable, Sendable {
        var id: UUID
        var name: String
        var colorIndex: Int
        var isMuted: Bool
        var isSoloed: Bool
        var gain: Float
        var clips: [ClipManifest]
    }

    struct ClipManifest: Codable, Equatable, Sendable {
        var id: UUID
        var name: String
        var startTime: Double
        var sourceStart: Double
        var duration: Double
        var bufferID: UUID
    }

    var version: Int
    var title: String
    var sampleRate: Double
    var tracks: [TrackManifest]

    init(project: AudioProject) {
        self.version = Self.currentVersion
        self.title = project.title
        self.sampleRate = project.sampleRate
        self.tracks = project.tracks.map { track in
            TrackManifest(id: track.id,
                          name: track.name,
                          colorIndex: track.colorIndex,
                          isMuted: track.isMuted,
                          isSoloed: track.isSoloed,
                          gain: track.gain,
                          clips: track.clips.map { clip in
                              ClipManifest(id: clip.id,
                                           name: clip.name,
                                           startTime: clip.startTime,
                                           sourceStart: clip.sourceStart,
                                           duration: clip.duration,
                                           bufferID: clip.buffer.id)
                          })
        }
    }

    /// Rebuilds a project from its manifest plus decoded media buffers.
    /// Clips whose media file is missing are dropped; tracks stay in place.
    func rehydrate(buffers: [UUID: AudioBuffer]) -> AudioProject {
        let rebuiltTracks: [Track] = self.tracks.map { track in
            let rebuiltClips: [AudioClip] = track.clips.compactMap { clip in
                guard let buffer = buffers[clip.bufferID] else { return nil }
                return AudioClip(id: clip.id,
                                 name: clip.name,
                                 startTime: clip.startTime,
                                 buffer: buffer,
                                 sourceStart: clip.sourceStart,
                                 duration: clip.duration)
            }
            return Track(id: track.id,
                         name: track.name,
                         colorIndex: track.colorIndex,
                         isMuted: track.isMuted,
                         isSoloed: track.isSoloed,
                         gain: track.gain,
                         clips: rebuiltClips.sorted {
                             $0.startTime == $1.startTime ? $0.id.uuidString < $1.id.uuidString : $0.startTime < $1.startTime
                         })
        }
        return AudioProject(title: title, sampleRate: sampleRate, tracks: rebuiltTracks)
    }
}
