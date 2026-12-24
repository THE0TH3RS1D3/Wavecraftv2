import Foundation

/// All editing rules live here. The type is independent of SwiftUI and
/// AVFoundation so it can be tested on any platform.
struct ProjectEditor: Sendable {
    private(set) var project: AudioProject
    private var undoStack: [UndoEntry] = []
    private var redoStack: [UndoEntry] = []
    private var transaction: UndoEntry?
    var clipboard: ClipboardPayload?

    static let minimumClipDuration: Double = 0.05
    static let trackColorCount = 6
    static let maximumUndoSteps = 60

    init(project: AudioProject) {
        self.project = project
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var undoTitle: String? { undoStack.last?.name }
    var redoTitle: String? { redoStack.last?.name }
    var isEditing: Bool { transaction != nil }

    // MARK: - Undo transactions

    /// Starts a grouped edit. Repeated calls while a group is open do nothing.
    mutating func beginEdit(_ name: String) {
        guard transaction == nil else { return }
        transaction = UndoEntry(name: name, project: project)
    }

    /// Closes the group. An unchanged group does not create an undo step.
    mutating func commitEdit() {
        guard let pending = transaction else { return }
        transaction = nil
        guard pending.project != project else { return }
        undoStack.append(pending)
        if undoStack.count > Self.maximumUndoSteps {
            undoStack.removeFirst(undoStack.count - Self.maximumUndoSteps)
        }
        redoStack.removeAll()
    }

    mutating func cancelEdit() {
        if let pending = transaction {
            project = pending.project
        }
        transaction = nil
    }

    private mutating func perform(_ name: String, _ body: (inout AudioProject) -> Void) {
        let ownsTransaction = transaction == nil
        if ownsTransaction { beginEdit(name) }
        body(&project)
        if ownsTransaction { commitEdit() }
    }

    @discardableResult
    mutating func undo() -> String? {
        guard transaction == nil, let entry = undoStack.popLast() else { return nil }
        redoStack.append(UndoEntry(name: entry.name, project: project))
        project = entry.project
        return entry.name
    }

    @discardableResult
    mutating func redo() -> String? {
        guard transaction == nil, let entry = redoStack.popLast() else { return nil }
        undoStack.append(UndoEntry(name: entry.name, project: project))
        project = entry.project
        return entry.name
    }

    // MARK: - Tracks

    @discardableResult
    mutating func addTrack(name: String? = nil, colorIndex: Int? = nil) -> UUID {
        let id = UUID()
        perform("Add Track") { project in
            let fallbackName = "Track \(project.tracks.count + 1)"
            let resolvedName = Self.uniqueTrackName(base: name ?? fallbackName, in: project)
            let resolvedColor = colorIndex ?? Self.nextColorIndex(in: project)
            project.tracks.append(Track(id: id, name: resolvedName, colorIndex: resolvedColor))
        }
        return id
    }

    mutating func removeTrack(_ id: UUID) {
        guard project.tracks.contains(where: { $0.id == id }) else { return }
        perform("Delete Track") { project in
            project.tracks.removeAll { $0.id == id }
        }
    }

    mutating func renameTrack(_ id: UUID, to name: String) {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty,
              let index = project.tracks.firstIndex(where: { $0.id == id }),
              project.tracks[index].name != cleaned else { return }
        perform("Rename Track") { project in
            if let target = project.tracks.firstIndex(where: { $0.id == id }) {
                project.tracks[target].name = cleaned
            }
        }
    }

    mutating func toggleMute(_ id: UUID) {
        guard project.tracks.contains(where: { $0.id == id }) else { return }
        perform("Toggle Mute") { project in
            if let target = project.tracks.firstIndex(where: { $0.id == id }) {
                project.tracks[target].isMuted.toggle()
            }
        }
    }

    mutating func toggleSolo(_ id: UUID) {
        guard project.tracks.contains(where: { $0.id == id }) else { return }
        perform("Toggle Solo") { project in
            if let target = project.tracks.firstIndex(where: { $0.id == id }) {
                project.tracks[target].isSoloed.toggle()
            }
        }
    }

    mutating func setTrackGain(_ id: UUID, gain: Float) {
        let clamped = max(0, min(2, gain))
        guard let index = project.tracks.firstIndex(where: { $0.id == id }),
              abs(project.tracks[index].gain - clamped) > 0.000_001 else { return }
        perform("Adjust Gain") { project in
            if let target = project.tracks.firstIndex(where: { $0.id == id }) {
                project.tracks[target].gain = clamped
            }
        }
    }

    // MARK: - Clips

    /// Adds a clip. If `trackID` is nil or missing, a track named after the
    /// audio is created first.
    @discardableResult
    mutating func addClip(buffer: AudioBuffer,
                          name: String,
                          to trackID: UUID?,
                          at time: Double) -> UUID? {
        guard !buffer.isEmpty else { return nil }
        let clipID = UUID()
        let fallbackTrackName = name.isEmpty ? "Audio" : name
        perform("Add Clip") { project in
            var targetID = trackID
            if targetID == nil || !project.tracks.contains(where: { $0.id == targetID }) {
                let trackName = Self.uniqueTrackName(base: fallbackTrackName, in: project)
                let newTrack = Track(name: trackName, colorIndex: Self.nextColorIndex(in: project))
                project.tracks.append(newTrack)
                targetID = newTrack.id
            }
            guard let trackIndex = project.tracks.firstIndex(where: { $0.id == targetID }) else { return }
            let clip = AudioClip(id: clipID,
                                 name: fallbackTrackName,
                                 startTime: max(0, time),
                                 buffer: buffer)
            project.tracks[trackIndex].clips.append(clip)
            project.tracks[trackIndex].clips = Self.sortedClips(project.tracks[trackIndex].clips)
        }
        return clipID
    }

    /// Moves a clip to a track and start time. Overlaps are allowed.
    @discardableResult
    mutating func moveClip(id: UUID, toTrackID targetTrackID: UUID, startTime: Double) -> Bool {
        guard let location = Self.locateClip(id, in: project),
              project.tracks.contains(where: { $0.id == targetTrackID }) else { return false }
        let clip = project.tracks[location.trackIndex].clips[location.clipIndex]
        let newStart = max(0, startTime)
        let sameTrack = project.tracks[location.trackIndex].id == targetTrackID
        guard !sameTrack || abs(clip.startTime - newStart) > 0.000_000_1 else { return false }

        perform("Move Clip") { project in
            guard let current = Self.locateClip(id, in: project),
                  let targetIndex = project.tracks.firstIndex(where: { $0.id == targetTrackID }) else { return }
            var moving = project.tracks[current.trackIndex].clips.remove(at: current.clipIndex)
            moving.startTime = newStart
            project.tracks[targetIndex].clips.append(moving)
            project.tracks[targetIndex].clips = Self.sortedClips(project.tracks[targetIndex].clips)
        }
        return true
    }

    /// Drags either edge of a clip. Pass only one of the two proposed edges.
    /// The clip can be extended back out to the limits of its source buffer.
    @discardableResult
    mutating func trimClip(id: UUID,
                           leadingTo proposedStart: Double? = nil,
                           trailingTo proposedEnd: Double? = nil) -> Bool {
        guard let location = Self.locateClip(id, in: project) else { return false }
        let clip = project.tracks[location.trackIndex].clips[location.clipIndex]
        let minimum = Self.minimumClipDuration
        var newStart = clip.startTime
        var newEnd = clip.endTime

        if let proposedStart {
            let lower = max(0, clip.startTime - clip.sourceStart)
            let upper = clip.endTime - minimum
            guard upper >= lower else { return false }
            newStart = min(max(proposedStart, lower), upper)
        } else if let proposedEnd {
            let lower = clip.startTime + minimum
            let upper = clip.startTime + max(0, clip.buffer.duration - clip.sourceStart)
            guard upper >= lower else { return false }
            newEnd = min(max(proposedEnd, lower), upper)
        } else {
            return false
        }

        guard abs(newStart - clip.startTime) > 0.000_000_1 || abs(newEnd - clip.endTime) > 0.000_000_1 else {
            return false
        }

        perform("Trim Clip") { project in
            guard let current = Self.locateClip(id, in: project) else { return }
            var updated = project.tracks[current.trackIndex].clips[current.clipIndex]
            let deltaStart = newStart - updated.startTime
            updated.sourceStart = max(0, updated.sourceStart + deltaStart)
            updated.startTime = max(0, newStart)
            updated.duration = max(minimum, newEnd - updated.startTime)
            project.tracks[current.trackIndex].clips[current.clipIndex] = updated
        }
        return true
    }

    /// Crops to the selection. With a clip ID only that clip is cropped;
    /// without one, every clip that overlaps the selection is cropped.
    @discardableResult
    mutating func cropToRange(_ range: TimeRange, clipID: UUID? = nil) -> Bool {
        let clean = TimeRange(start: max(0, range.start), end: range.end)
        guard clean.length > 0.001 else { return false }
        let before = project
        perform("Crop") { project in
            if let clipID {
                guard let location = Self.locateClip(clipID, in: project) else { return }
                let clip = project.tracks[location.trackIndex].clips[location.clipIndex]
                guard let intersection = clip.timeRange.intersection(clean) else { return }
                project.tracks[location.trackIndex].clips[location.clipIndex] = Self.cropped(clip, to: intersection)
            } else {
                for trackIndex in project.tracks.indices {
                    for clipIndex in project.tracks[trackIndex].clips.indices {
                        let clip = project.tracks[trackIndex].clips[clipIndex]
                        guard let intersection = clip.timeRange.intersection(clean) else { continue }
                        project.tracks[trackIndex].clips[clipIndex] = Self.cropped(clip, to: intersection)
                    }
                }
            }
        }
        return project != before
    }

    /// Removes audio inside the range and closes the gap. With a clip ID the
    /// edit stays inside that clip. Without one, every track that has audio
    /// inside the range ripples left.
    @discardableResult
    mutating func deleteRange(_ range: TimeRange, clipID: UUID? = nil) -> Bool {
        let before = project
        perform("Delete") { project in
            Self.applyDelete(range, clipID: clipID, in: &project)
        }
        return project != before
    }

    /// Copies the selected audio to the internal clipboard. With a clip ID the
    /// raw clip audio is copied; without one, the audible mix is copied.
    @discardableResult
    mutating func copy(range: TimeRange, clipID: UUID? = nil) -> Bool {
        let clean = TimeRange(start: max(0, range.start), end: range.end)
        guard clean.length > 0.001 else { return false }

        if let clipID {
            guard let location = Self.locateClip(clipID, in: project) else { return false }
            let clip = project.tracks[location.trackIndex].clips[location.clipIndex]
            guard let intersection = clip.timeRange.intersection(clean) else { return false }
            let sampleRate = clip.buffer.sampleRate
            let startFrame = Int(((clip.sourceStart + (intersection.start - clip.startTime)) * sampleRate).rounded())
            let frameCount = Int((intersection.length * sampleRate).rounded())
            let buffer = clip.buffer.slice(from: startFrame, to: startFrame + frameCount)
            guard !buffer.isEmpty else { return false }
            clipboard = ClipboardPayload(name: clip.name, buffer: buffer)
            return true
        }

        let mix = AudioMath.render(project: project, range: clean)
        guard !mix.isEmpty else { return false }
        let buffer = AudioBuffer(left: mix.left, right: mix.right, sampleRate: mix.sampleRate)
        clipboard = ClipboardPayload(name: "Selection", buffer: buffer)
        return true
    }

    @discardableResult
    mutating func cut(range: TimeRange, clipID: UUID? = nil) -> Bool {
        guard copy(range: range, clipID: clipID) else { return false }
        let before = project
        perform("Cut") { project in
            Self.applyDelete(range, clipID: clipID, in: &project)
        }
        return project != before
    }

    /// Pastes the clipboard at a time. Overlaps with existing clips are mixed.
    @discardableResult
    mutating func paste(at time: Double, to trackID: UUID? = nil) -> UUID? {
        guard let payload = clipboard, !payload.buffer.isEmpty else { return nil }
        let newClipID = UUID()
        let copyBuffer = payload.buffer.duplicated()
        let clipName = payload.name
        perform("Paste") { project in
            var targetID = trackID
            if targetID == nil || !project.tracks.contains(where: { $0.id == targetID }) {
                let newTrack = Track(name: Self.uniqueTrackName(base: "Pasted Audio", in: project),
                                     colorIndex: Self.nextColorIndex(in: project))
                project.tracks.append(newTrack)
                targetID = newTrack.id
            }
            guard let trackIndex = project.tracks.firstIndex(where: { $0.id == targetID }) else { return }
            let clip = AudioClip(id: newClipID, name: clipName, startTime: max(0, time), buffer: copyBuffer)
            project.tracks[trackIndex].clips.append(clip)
            project.tracks[trackIndex].clips = Self.sortedClips(project.tracks[trackIndex].clips)
        }
        return newClipID
    }

    /// Splits a clip, or every clip crossing the time when no clip ID is given.
    @discardableResult
    mutating func split(at time: Double, clipID: UUID? = nil) -> [UUID] {
        let before = project
        var rightIDs: [UUID] = []
        let minimum = Self.minimumClipDuration

        perform("Split") { project in
            var targets: [(trackIndex: Int, clipIndex: Int)] = []
            if let clipID, let location = Self.locateClip(clipID, in: project) {
                targets = [location]
            } else {
                for (trackIndex, track) in project.tracks.enumerated() {
                    for (clipIndex, clip) in track.clips.enumerated()
                    where clip.startTime + minimum <= time && time <= clip.endTime - minimum {
                        targets.append((trackIndex: trackIndex, clipIndex: clipIndex))
                    }
                }
            }

            for target in targets {
                guard target.trackIndex < project.tracks.count,
                      target.clipIndex < project.tracks[target.trackIndex].clips.count else { continue }
                let clip = project.tracks[target.trackIndex].clips[target.clipIndex]
                let leftDuration = time - clip.startTime
                let rightDuration = clip.endTime - time
                guard leftDuration >= minimum - 0.000_001,
                      rightDuration >= minimum - 0.000_001 else { continue }

                var left = clip
                left.duration = leftDuration
                let right = AudioClip(name: clip.name,
                                      startTime: time,
                                      buffer: clip.buffer,
                                      sourceStart: clip.sourceStart + leftDuration,
                                      duration: rightDuration)
                project.tracks[target.trackIndex].clips[target.clipIndex] = left
                project.tracks[target.trackIndex].clips.append(right)
                rightIDs.append(right.id)
            }

            for trackIndex in project.tracks.indices {
                project.tracks[trackIndex].clips = Self.sortedClips(project.tracks[trackIndex].clips)
            }
        }

        return project == before ? [] : rightIDs
    }

    // MARK: - Effects

    /// Applies a destructive effect to the selection inside a clip, or to the
    /// whole clip when no selection overlaps it. Uses a fresh buffer copy.
    @discardableResult
    mutating func applyEffect(_ effect: AudioEffect, to clipID: UUID, range: TimeRange? = nil) -> Bool {
        guard let location = Self.locateClip(clipID, in: project) else { return false }
        let clip = project.tracks[location.trackIndex].clips[location.clipIndex]

        let target: TimeRange
        if let range, let intersection = clip.timeRange.intersection(range), intersection.length > 0.001 {
            target = intersection
        } else {
            target = clip.timeRange
        }

        let sampleRate = clip.buffer.sampleRate
        let startFrame = max(0, Int(((clip.sourceStart + (target.start - clip.startTime)) * sampleRate).rounded()))
        let endFrame = min(clip.buffer.frameCount,
                           Int(((clip.sourceStart + (target.end - clip.startTime)) * sampleRate).rounded()))
        guard endFrame - startFrame > 1 else { return false }

        var processed = clip.buffer.duplicated()
        Self.apply(effect, to: &processed, startFrame: startFrame, endFrame: endFrame)
        guard processed.left != clip.buffer.left || processed.right != clip.buffer.right else { return false }

        let before = project
        perform(effect.title) { project in
            guard let current = Self.locateClip(clipID, in: project) else { return }
            project.tracks[current.trackIndex].clips[current.clipIndex].buffer = processed
        }
        return project != before
    }

    // MARK: - Helpers

    static func locateClip(_ clipID: UUID, in project: AudioProject) -> (trackIndex: Int, clipIndex: Int)? {
        for (trackIndex, track) in project.tracks.enumerated() {
            if let clipIndex = track.clips.firstIndex(where: { $0.id == clipID }) {
                return (trackIndex, clipIndex)
            }
        }
        return nil
    }

    static func sortedClips(_ clips: [AudioClip]) -> [AudioClip] {
        clips.sorted { first, second in
            if abs(first.startTime - second.startTime) > 0.000_000_1 {
                return first.startTime < second.startTime
            }
            return first.id.uuidString < second.id.uuidString
        }
    }

    static func nextColorIndex(in project: AudioProject) -> Int {
        let next = (project.tracks.map(\.colorIndex).max() ?? -1) + 1
        return ((next % trackColorCount) + trackColorCount) % trackColorCount
    }

    static func uniqueTrackName(base: String, in project: AudioProject) -> String {
        let cleaned = base.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = cleaned.isEmpty ? "Track" : cleaned
        let existing = Set(project.tracks.map(\.name))
        if !existing.contains(candidate) { return candidate }
        var suffix = 2
        while existing.contains("\(candidate) \(suffix)") { suffix += 1 }
        return "\(candidate) \(suffix)"
    }

    private static func cropped(_ clip: AudioClip, to range: TimeRange) -> AudioClip {
        var updated = clip
        updated.sourceStart = clip.sourceStart + (range.start - clip.startTime)
        updated.startTime = range.start
        updated.duration = range.length
        return updated
    }

    private static func applyDelete(_ range: TimeRange, clipID: UUID?, in project: inout AudioProject) {
        let projectEnd = project.duration
        let lower = max(0, range.start)
        let upper = min(projectEnd, range.end)
        guard upper - lower > 0.001 else { return }
        let cut = TimeRange(start: lower, end: upper)

        if let clipID {
            guard let location = locateClip(clipID, in: project) else { return }
            let clip = project.tracks[location.trackIndex].clips[location.clipIndex]
            guard let intersection = clip.timeRange.intersection(cut) else { return }
            var pieces: [AudioClip] = []

            let leftDuration = intersection.start - clip.startTime
            if leftDuration > 0.001 {
                var left = clip
                left.duration = leftDuration
                pieces.append(left)
            }
            let rightDuration = clip.endTime - intersection.end
            if rightDuration > 0.001 {
                let right = AudioClip(name: clip.name,
                                      startTime: intersection.start,
                                      buffer: clip.buffer,
                                      sourceStart: clip.sourceStart + (intersection.end - clip.startTime),
                                      duration: rightDuration)
                pieces.append(right)
            }

            project.tracks[location.trackIndex].clips.remove(at: location.clipIndex)
            project.tracks[location.trackIndex].clips.append(contentsOf: pieces)
            project.tracks[location.trackIndex].clips = sortedClips(project.tracks[location.trackIndex].clips)
            return
        }

        for trackIndex in project.tracks.indices {
            let clips = project.tracks[trackIndex].clips
            let affected = clips.contains { max($0.startTime, cut.start) < min($0.endTime, cut.end) }
            guard affected else { continue }

            var updated: [AudioClip] = []
            for clip in clips {
                if clip.endTime <= cut.start + 0.000_5 {
                    updated.append(clip)
                } else if clip.startTime >= cut.end - 0.000_5 {
                    var shifted = clip
                    shifted.startTime = max(0, clip.startTime - cut.length)
                    updated.append(shifted)
                } else {
                    let leftDuration = cut.start - clip.startTime
                    if leftDuration > 0.001 {
                        var left = clip
                        left.duration = leftDuration
                        updated.append(left)
                    }
                    let rightDuration = clip.endTime - cut.end
                    if rightDuration > 0.001 {
                        let right = AudioClip(name: clip.name,
                                              startTime: cut.start,
                                              buffer: clip.buffer,
                                              sourceStart: clip.sourceStart + (cut.end - clip.startTime),
                                              duration: rightDuration)
                        updated.append(right)
                    }
                }
            }
            project.tracks[trackIndex].clips = sortedClips(updated)
        }
    }

    private static func apply(_ effect: AudioEffect,
                              to buffer: inout AudioBuffer,
                              startFrame: Int,
                              endFrame: Int) {
        let count = endFrame - startFrame
        guard count > 0 else { return }

        switch effect {
        case .amplify(let decibels):
            let factor = Float(pow(10.0, Double(decibels) / 20.0))
            for index in startFrame..<endFrame {
                buffer.left[index] = max(-1, min(1, buffer.left[index] * factor))
                buffer.right[index] = max(-1, min(1, buffer.right[index] * factor))
            }

        case .normalize(let targetPeak):
            var peak: Float = 0
            for index in startFrame..<endFrame {
                peak = max(peak, max(abs(buffer.left[index]), abs(buffer.right[index])))
            }
            guard peak > 0.000_001, targetPeak > 0 else { return }
            let factor = targetPeak / peak
            for index in startFrame..<endFrame {
                buffer.left[index] = max(-1, min(1, buffer.left[index] * factor))
                buffer.right[index] = max(-1, min(1, buffer.right[index] * factor))
            }

        case .fadeIn:
            let denominator = Float(max(1, count - 1))
            for offset in 0..<count {
                let gain = Float(offset) / denominator
                buffer.left[startFrame + offset] *= gain
                buffer.right[startFrame + offset] *= gain
            }

        case .fadeOut:
            let denominator = Float(max(1, count - 1))
            for offset in 0..<count {
                let gain = 1 - Float(offset) / denominator
                buffer.left[startFrame + offset] *= gain
                buffer.right[startFrame + offset] *= gain
            }

        case .reverse:
            let range = startFrame..<endFrame
            let reversedLeft = Array(buffer.left[range].reversed())
            let reversedRight = Array(buffer.right[range].reversed())
            buffer.left.replaceSubrange(range, with: reversedLeft)
            buffer.right.replaceSubrange(range, with: reversedRight)
        }
    }
}
