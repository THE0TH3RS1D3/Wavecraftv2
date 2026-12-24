import Foundation
import Observation

/// The single source of truth for the editor screen. It wraps the pure
/// ProjectEditor with playback, recording, import/export, viewport and UI state.
@MainActor
@Observable
final class EditorStore {
    var editor: ProjectEditor
    let playback: PlaybackController
    let recorder: RecordingController

    // Editing state
    var mode: EditorMode = .select
    var selectedClipID: UUID?
    var activeTrackID: UUID?
    var selection: TimeRange?

    // Timeline viewport
    var zoom: Double = 1.0
    var scrollTime: Double = 0
    var laneWidth: Double = 292
    let tailSeconds: Double = 2.5
    let maximumZoom: Double = 40

    // UI state
    var isImporting = false
    var isExporting = false
    var isSaving = false
    var isPreparingRecording = false
    var toast: String?
    var alertMessage: String?
    var changeCount: Int = 1
    var lastSavedAt: Date?

    @ObservationIgnored private var recordStartTime: Double = 0
    @ObservationIgnored private var recordTrackID: UUID?
    @ObservationIgnored private var recordingCounter: Int = 0

    init(project: AudioProject) {
        self.editor = ProjectEditor(project: project)
        self.playback = PlaybackController()
        self.recorder = RecordingController()
        self.activeTrackID = project.tracks.first?.id
    }

    // MARK: - Read-only views of the project

    var project: AudioProject { editor.project }
    var canUndo: Bool { editor.canUndo }
    var canRedo: Bool { editor.canRedo }
    var undoTitle: String? { editor.undoTitle }
    var redoTitle: String? { editor.redoTitle }
    var isBusy: Bool { isImporting || isExporting }
    var canEdit: Bool { !recorder.isRecording && !isPreparingRecording && !isImporting }

    func clip(id: UUID) -> AudioClip? {
        guard let location = ProjectEditor.locateClip(id, in: project) else { return nil }
        return project.tracks[location.trackIndex].clips[location.clipIndex]
    }

    func trackID(forClip clipID: UUID) -> UUID? {
        guard let location = ProjectEditor.locateClip(clipID, in: project) else { return nil }
        return project.tracks[location.trackIndex].id
    }

    func hitClip(at time: Double, inTrack trackID: UUID) -> AudioClip? {
        guard let track = project.tracks.first(where: { $0.id == trackID }) else { return nil }
        return track.clips.last { $0.startTime <= time && time <= $0.endTime }
    }

    func trackIndex(_ trackID: UUID) -> Int? {
        project.tracks.firstIndex { $0.id == trackID }
    }

    // MARK: - Contextual actions

    var canCrop: Bool {
        canEdit && selection != nil
    }

    var canDelete: Bool {
        canEdit && selection != nil
    }

    var canCopy: Bool {
        canEdit && selection != nil
    }

    var canCut: Bool {
        canEdit && selection != nil
    }

    var canPaste: Bool {
        canEdit && editor.clipboard != nil
    }

    var canApplyEffect: Bool {
        guard canEdit, let selectedClipID else { return false }
        return clip(id: selectedClipID) != nil
    }

    var canSplit: Bool {
        guard canEdit else { return false }
        let time = playback.playhead
        let minimum = ProjectEditor.minimumClipDuration
        if let selectedClipID, let selected = clip(id: selectedClipID) {
            return selected.startTime + minimum <= time && time <= selected.endTime - minimum
        }
        return project.tracks.contains { track in
            track.clips.contains { $0.startTime + minimum <= time && time <= $0.endTime - minimum }
        }
    }

    var hintText: String {
        if recorder.isRecording {
            return "Recording… tap the red button to stop and add the clip."
        }
        if isPreparingRecording {
            return "Waiting for microphone access…"
        }
        if selection != nil {
            if selectedClipID != nil {
                return "Selection ready. Crop, Split, Delete, Copy, or apply an Effect."
            }
            return "Time selection spans tracks. Delete ripples every track it touches."
        }
        switch mode {
        case .select:
            return "Drag across a clip to select. Drag the white handles to crop."
        case .move:
            return "Drag a clip to move it. Drag edges to trim. Drop audio files here."
        }
    }

    func selectionApplies(to trackID: UUID) -> Bool {
        guard let selection, !selection.isEmpty else { return false }
        guard let selectedClipID else { return true }
        return self.trackID(forClip: selectedClipID) == trackID
    }

    // MARK: - Viewport

    var fitSpan: Double {
        max(project.duration + tailSeconds, 8.0)
    }

    var pixelsPerSecond: Double {
        laneWidth / max(1, fitSpan) * zoom
    }

    var visibleSpan: Double {
        fitSpan / zoom
    }

    var viewportEndTime: Double {
        scrollTime + visibleSpan
    }

    func x(for time: Double) -> CGFloat {
        CGFloat((time - scrollTime) * pixelsPerSecond)
    }

    func time(atX x: CGFloat) -> Double {
        scrollTime + Double(x) / pixelsPerSecond
    }

    func setLaneWidth(_ width: Double) {
        let clamped = max(80, width)
        guard abs(clamped - laneWidth) > 0.25 else { return }
        let center = scrollTime + visibleSpan / 2
        laneWidth = clamped
        scrollTime = clampedScrollTime(center - visibleSpan / 2)
    }

    func setZoom(_ newZoom: Double, anchor: Double? = nil) {
        let clamped = min(maximumZoom, max(1, newZoom))
        guard abs(clamped - zoom) > 0.000_1 else { return }
        let oldSpan = visibleSpan
        if let anchor {
            let fraction = max(0, min(1, (anchor - scrollTime) / max(0.000_1, oldSpan)))
            zoom = clamped
            scrollTime = clampedScrollTime(anchor - fraction * visibleSpan)
        } else {
            let center = scrollTime + oldSpan / 2
            zoom = clamped
            scrollTime = clampedScrollTime(center - visibleSpan / 2)
        }
    }

    func zoomIn() {
        setZoom(zoom * 1.6)
    }

    func zoomOut() {
        setZoom(zoom / 1.6)
    }

    func fitTimeline() {
        zoom = 1
        scrollTime = 0
    }

    func setScrollTime(_ value: Double) {
        let clamped = clampedScrollTime(value)
        if abs(clamped - scrollTime) > 0.000_1 {
            scrollTime = clamped
        }
    }

    private func clampedScrollTime(_ value: Double) -> Double {
        let maximum = max(0, fitSpan - visibleSpan)
        return min(max(0, value), maximum)
    }

    private func revealPlayhead(force: Bool = false) {
        let span = visibleSpan
        let playhead = playback.playhead
        let safeLeft = scrollTime + span * 0.04
        let safeRight = scrollTime + span * 0.88
        if force || playhead < safeLeft || playhead > safeRight {
            setScrollTime(playhead - span * 0.12)
        }
    }

    // MARK: - Selection

    func clampedSelection(_ raw: TimeRange) -> TimeRange? {
        let upper = max(project.duration, 0)
        guard upper > 0 else { return nil }
        let lower = max(0, min(raw.start, upper))
        let top = max(0, min(raw.end, upper))
        guard top - lower >= 0.02 else { return nil }
        return TimeRange(start: lower, end: top)
    }

    func setSelection(_ range: TimeRange, clipID: UUID?, trackID: UUID?) {
        guard let clean = clampedSelection(range) else { return }
        selection = clean
        selectedClipID = clipID
        if let clipID, let owner = self.trackID(forClip: clipID) {
            activeTrackID = owner
        } else if let trackID {
            activeTrackID = trackID
        }
    }

    func clearSelection() {
        selection = nil
    }

    func clearClipSelection() {
        selection = nil
        selectedClipID = nil
    }

    func selectClipByID(_ id: UUID) {
        guard let location = ProjectEditor.locateClip(id, in: project) else { return }
        selectedClipID = id
        activeTrackID = project.tracks[location.trackIndex].id
        selection = nil
    }

    func handleTap(at time: Double, clipID: UUID?, trackID: UUID) {
        guard canEdit else { return }
        let target = max(0, min(time, max(project.duration, 0)))
        selection = nil
        if let clipID, clip(id: clipID) != nil {
            selectedClipID = clipID
        } else {
            selectedClipID = nil
        }
        activeTrackID = trackID
        seek(to: target)
    }

    // MARK: - Undo transactions and live edits

    private func editWillChangeProject() {
        if playback.isPlaying {
            playback.pause()
        }
    }

    func beginInteractiveEdit(_ name: String) {
        guard canEdit, !editor.isEditing else { return }
        editWillChangeProject()
        editor.beginEdit(name)
    }

    func commitInteractiveEdit() {
        guard editor.isEditing else { return }
        editor.commitEdit()
        verifyState()
        bumpChange()
    }

    func cancelInteractiveEdit() {
        guard editor.isEditing else { return }
        editor.cancelEdit()
        verifyState()
    }

    func liveMoveClip(_ id: UUID, toTrackID trackID: UUID, startTime: Double) {
        guard canEdit else { return }
        editor.moveClip(id: id, toTrackID: trackID, startTime: startTime)
    }

    func liveTrimClip(_ id: UUID, leadingTo newStart: Double) {
        guard canEdit else { return }
        editor.trimClip(id: id, leadingTo: newStart)
    }

    func liveTrimClip(_ id: UUID, trailingTo newEnd: Double) {
        guard canEdit else { return }
        editor.trimClip(id: id, trailingTo: newEnd)
    }

    func liveSetTrackGain(_ trackID: UUID, _ gain: Float) {
        guard canEdit else { return }
        editor.setTrackGain(trackID, gain: gain)
    }

    func bumpChange() {
        changeCount += 1
    }

    private func verifyState() {
        if let selectedClipID, clip(id: selectedClipID) == nil {
            self.selectedClipID = nil
        }
        if let activeTrackID, !project.tracks.contains(where: { $0.id == activeTrackID }) {
            self.activeTrackID = project.tracks.first?.id
        }
        if selectedClipID == nil, let activeTrackID, !project.tracks.contains(where: { $0.id == activeTrackID }) {
            self.activeTrackID = project.tracks.first?.id
        }

        if let current = selection {
            let projectEnd = max(project.duration, 0)
            let lower = max(0, min(current.start, projectEnd))
            let upper = max(lower, min(current.end, projectEnd))
            var trimmed = TimeRange(start: lower, end: upper)

            if let selectedClipID, let selected = clip(id: selectedClipID) {
                if let intersection = trimmed.intersection(selected.timeRange), intersection.length >= 0.02 {
                    trimmed = intersection
                } else {
                    selection = nil
                    trimmed = TimeRange(start: 0, end: 0)
                }
            }
            if trimmed.length >= 0.02 {
                selection = trimmed
            } else {
                selection = nil
            }
        }

        playback.playhead = max(0, min(playback.playhead, max(project.duration, 0)))
        scrollTime = clampedScrollTime(scrollTime)
        zoom = min(maximumZoom, max(1, zoom))
    }

    // MARK: - Undo / redo

    func undo() {
        guard canEdit else { return }
        editWillChangeProject()
        guard let title = editor.undo() else { return }
        selection = nil
        selectedClipID = nil
        verifyState()
        bumpChange()
        toast = "Undid \(title)"
    }

    func redo() {
        guard canEdit else { return }
        editWillChangeProject()
        guard let title = editor.redo() else { return }
        selection = nil
        selectedClipID = nil
        verifyState()
        bumpChange()
        toast = "Redid \(title)"
    }

    // MARK: - Edit actions

    func cropSelection() {
        guard canEdit, let currentSelection = selection else { return }
        let targetClip = selectedClipID
        editWillChangeProject()
        let changed = editor.cropToRange(currentSelection, clipID: targetClip)
        guard changed else {
            toast = "Nothing to crop in this range"
            return
        }
        selection = nil
        verifyState()
        bumpChange()
        toast = "Cropped to selection"
    }

    func deleteSelection() {
        guard canEdit, let currentSelection = selection else { return }
        let targetClip = selectedClipID
        if let targetClip, let owner = trackID(forClip: targetClip) {
            activeTrackID = owner
        }
        editWillChangeProject()
        let changed = editor.deleteRange(currentSelection, clipID: targetClip)
        guard changed else {
            toast = "Nothing to delete in this range"
            return
        }
        selection = nil
        selectedClipID = nil
        verifyState()
        bumpChange()
        toast = "Deleted selection"
    }

    func copySelection() {
        guard canEdit, let currentSelection = selection else { return }
        guard editor.copy(range: currentSelection, clipID: selectedClipID) else {
            toast = "Nothing to copy"
            return
        }
        toast = "Copied \(Timecode.seconds(currentSelection.length))"
    }

    func cutSelection() {
        guard canEdit, let currentSelection = selection else { return }
        let targetClip = selectedClipID
        if let targetClip, let owner = trackID(forClip: targetClip) {
            activeTrackID = owner
        }
        editWillChangeProject()
        let changed = editor.cut(range: currentSelection, clipID: targetClip)
        guard editor.clipboard != nil else {
            toast = "Nothing to cut"
            return
        }
        selection = nil
        selectedClipID = nil
        verifyState()
        if changed {
            bumpChange()
            toast = "Cut \(Timecode.seconds(currentSelection.length))"
        } else {
            toast = "Copied selection"
        }
    }

    func pasteAtPlayhead() {
        guard canEdit else { return }
        let targetTrack = selectedClipID.flatMap { trackID(forClip: $0) } ?? activeTrackID
        editWillChangeProject()
        guard let newID = editor.paste(at: playback.playhead, to: targetTrack),
              let pasted = clip(id: newID) else {
            toast = "Nothing to paste"
            return
        }
        selectedClipID = newID
        activeTrackID = trackID(forClip: newID)
        selection = pasted.timeRange
        playback.playhead = pasted.endTime
        verifyState()
        revealPlayhead()
        bumpChange()
        toast = "Pasted at \(Timecode.display(pasted.startTime))"
    }

    func splitAtPlayhead() {
        guard canEdit else { return }
        let time = playback.playhead
        let minimum = ProjectEditor.minimumClipDuration
        var targetClip = selectedClipID
        if let selectedClipID, let selected = clip(id: selectedClipID) {
            let inside = selected.startTime + minimum <= time && time <= selected.endTime - minimum
            if !inside { targetClip = nil }
        }
        editWillChangeProject()
        let newIDs = editor.split(at: time, clipID: targetClip)
        guard !newIDs.isEmpty else {
            toast = "Move the playhead inside a clip to split"
            return
        }
        selectedClipID = targetClip != nil ? targetClip : nil
        selection = nil
        verifyState()
        bumpChange()
        toast = "Split at \(Timecode.display(time))"
    }

    func applyEffect(_ effect: AudioEffect) {
        guard canEdit, let clipID = selectedClipID, clip(id: clipID) != nil else {
            toast = "Select a clip first"
            return
        }
        let scope = selection == nil ? "clip" : "selection"
        editWillChangeProject()
        let changed = editor.applyEffect(effect, to: clipID, range: selection)
        guard changed else {
            toast = "Nothing to change"
            return
        }
        verifyState()
        bumpChange()
        toast = "\(effect.title) · \(scope)"
    }

    // MARK: - Track actions

    func addTrack() {
        guard canEdit else { return }
        editWillChangeProject()
        let newID = editor.addTrack()
        activeTrackID = newID
        bumpChange()
        toast = "Track added"
    }

    func removeTrack(_ id: UUID) {
        guard canEdit else { return }
        if let selectedClipID, trackID(forClip: selectedClipID) == id {
            self.selectedClipID = nil
            selection = nil
        }
        editWillChangeProject()
        editor.removeTrack(id)
        verifyState()
        bumpChange()
        toast = "Track deleted"
    }

    func toggleMute(_ id: UUID) {
        guard canEdit else { return }
        editWillChangeProject()
        editor.toggleMute(id)
        bumpChange()
    }

    func toggleSolo(_ id: UUID) {
        guard canEdit else { return }
        editWillChangeProject()
        editor.toggleSolo(id)
        bumpChange()
    }

    // MARK: - Drag and drop

    func dropClip(_ transfer: ClipTransfer, onto trackID: UUID, at time: Double) {
        guard canEdit, let moved = clip(id: transfer.clipID) else { return }
        guard project.tracks.contains(where: { $0.id == trackID }) else { return }
        editWillChangeProject()
        let newStart = max(0, time - transfer.grabOffset)
        let changed = editor.moveClip(id: transfer.clipID, toTrackID: trackID, startTime: newStart)
        selectedClipID = transfer.clipID
        activeTrackID = trackID
        selection = nil
        verifyState()
        guard changed else { return }
        bumpChange()
        toast = "Moved \(moved.name)"
    }

    /// Imports dropped or picked files. With a track and time, clips land on
    /// that lane at the drop point. Without them, each file gets its own track.
    /// Files copied in by a system drop pass `cleanUpSources` to remove their
    /// temporary copy once it has been decoded.
    func importFiles(_ urls: [URL],
                     onto trackID: UUID? = nil,
                     at time: Double? = nil,
                     cleanUpSources: Bool = false) {
        let fileURLs = urls.filter(\.isFileURL)
        guard !fileURLs.isEmpty else {
            alertMessage = "Drop audio files to import them."
            return
        }
        guard canEdit else { return }
        editWillChangeProject()
        isImporting = true

        Task { @MainActor in
            var addedIDs: [UUID] = []
            var failedNames: [String] = []
            var insertTime = time

            for url in fileURLs {
                defer {
                    if cleanUpSources {
                        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
                    }
                }
                do {
                    let buffer = try await Self.loadBufferInBackground(url)
                    let name = url.deletingPathExtension().lastPathComponent
                    if let clipID = editor.addClip(buffer: buffer,
                                                   name: name,
                                                   to: trackID,
                                                   at: insertTime ?? 0) {
                        addedIDs.append(clipID)
                        if let current = insertTime {
                            insertTime = current + buffer.duration + 0.1
                        }
                    }
                } catch {
                    failedNames.append(url.lastPathComponent)
                }
            }

            isImporting = false
            if let first = addedIDs.first, let firstClip = clip(id: first) {
                selectedClipID = first
                activeTrackID = self.trackID(forClip: first)
                selection = nil
                playback.playhead = firstClip.startTime
                verifyState()
                revealPlayhead(force: true)
                bumpChange()
                toast = addedIDs.count == 1
                    ? "Imported \(firstClip.name)"
                    : "Imported \(addedIDs.count) clips"
            }
            if !failedNames.isEmpty {
                if failedNames.count == 1 {
                    alertMessage = "Could not import \(failedNames[0]). Use a WAV, MP3, M4A, AIFF, or FLAC file."
                } else {
                    alertMessage = "Could not import \(failedNames.count) files. Check that each file is a supported audio file."
                }
            }
        }
    }

    nonisolated private static func loadBufferInBackground(_ url: URL) async throws -> AudioBuffer {
        try await Task.detached(priority: .userInitiated) {
            let scoped = url.startAccessingSecurityScopedResource()
            defer {
                if scoped { url.stopAccessingSecurityScopedResource() }
            }
            return try AudioFileIO.load(url: url)
        }.value
    }

    // MARK: - Project lifecycle

    func newProject() {
        guard canEdit else { return }
        playback.pause()
        playback.loopEnabled = false
        playback.playhead = 0
        editor = ProjectEditor(project: AudioProject(title: "Untitled Session"))
        mode = .select
        selectedClipID = nil
        activeTrackID = nil
        selection = nil
        zoom = 1
        scrollTime = 0
        bumpChange()
        toast = "New session"
    }

    func loadDemo() {
        guard canEdit else { return }
        playback.pause()
        playback.loopEnabled = false
        playback.playhead = 0
        editor = ProjectEditor(project: DemoProject.make())
        mode = .select
        selectedClipID = nil
        activeTrackID = project.tracks.first?.id
        selection = nil
        zoom = 1
        scrollTime = 0
        bumpChange()
        toast = "Demo session loaded"
    }

    // MARK: - Transport

    func tick() {
        if recorder.isRecording {
            playback.playhead = recordStartTime + recorder.elapsed
            revealPlayhead()
            return
        }
        playback.tick()
        if playback.isPlaying {
            revealPlayhead()
        }
    }

    func togglePlay() {
        guard canEdit else { return }
        if playback.isPlaying {
            playback.pause()
            return
        }
        startPlayback()
    }

    private func startPlayback() {
        guard !project.isEmpty else {
            toast = "Import, record, or load the demo to start."
            return
        }
        let mix = AudioMath.render(project: project)
        guard !mix.isEmpty else {
            toast = "There is no audible audio to play."
            return
        }
        let duration = mix.duration

        var loopRange: TimeRange?
        if playback.loopEnabled {
            if let currentSelection = selection,
               let clamped = clampedLoopRange(currentSelection, duration: duration) {
                loopRange = clamped
            } else if duration >= 0.08 {
                loopRange = TimeRange(start: 0, end: duration)
            }
        }

        var start = playback.playhead
        if let loopRange {
            start = loopRange.start
        } else {
            if start >= duration - 0.02 { start = 0 }
            start = max(0, min(start, duration))
        }

        do {
            try playback.play(mix: mix, from: start, loopRange: loopRange)
            revealPlayhead(force: true)
        } catch {
            alertMessage = "Playback failed: \(error.localizedDescription)"
        }
    }

    private func clampedLoopRange(_ range: TimeRange, duration: Double) -> TimeRange? {
        let lower = max(0, min(range.start, duration))
        let upper = max(0, min(range.end, duration))
        guard upper - lower >= 0.08 else { return nil }
        return TimeRange(start: lower, end: upper)
    }

    func stopPlayback() {
        guard canEdit else { return }
        playback.pause()
    }

    /// The stop button stops playback, or finishes an active recording.
    func stopTransport() {
        if recorder.isRecording {
            finishRecording()
        } else {
            stopPlayback()
        }
    }

    func seek(to time: Double) {
        guard canEdit else { return }
        let target = max(0, min(time, max(project.duration, 0)))
        let wasPlaying = playback.isPlaying
        if wasPlaying { playback.pause() }
        playback.playhead = target
        if wasPlaying { startPlayback() }
    }

    func skipToStart() {
        guard canEdit else { return }
        let wasPlaying = playback.isPlaying
        if wasPlaying { playback.pause() }
        playback.playhead = 0
        if wasPlaying { startPlayback() }
    }

    func skipToEnd() {
        guard canEdit else { return }
        playback.pause()
        playback.playhead = project.duration
    }

    func toggleLoop() {
        guard canEdit else { return }
        let wasPlaying = playback.isPlaying
        if wasPlaying { playback.pause() }
        playback.loopEnabled.toggle()
        if wasPlaying { startPlayback() }
        if playback.loopEnabled {
            toast = selection == nil ? "Looping the whole project" : "Looping the selection"
        } else {
            toast = "Loop off"
        }
    }

    // MARK: - Recording

    func toggleRecording() {
        if recorder.isRecording {
            finishRecording()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        guard canEdit, !isPreparingRecording else { return }
        editWillChangeProject()
        let startAt = playback.playhead
        let targetTrack = selectedClipID.flatMap { trackID(forClip: $0) } ?? activeTrackID
        isPreparingRecording = true

        Task { @MainActor in
            do {
                try await recorder.start()
                recordStartTime = startAt
                recordTrackID = targetTrack
                isPreparingRecording = false
                toast = "Recording…"
            } catch {
                isPreparingRecording = false
                alertMessage = error.localizedDescription
            }
        }
    }

    private func finishRecording() {
        guard recorder.isRecording, let url = recorder.stop() else { return }
        let startAt = recordStartTime
        let targetTrack = recordTrackID
        isImporting = true

        Task { @MainActor in
            defer {
                isImporting = false
                try? FileManager.default.removeItem(at: url)
            }
            do {
                let buffer = try await Self.loadBufferInBackground(url)
                guard buffer.duration >= ProjectEditor.minimumClipDuration else {
                    alertMessage = "The recording was too short to add."
                    return
                }
                recordingCounter += 1
                let name = "Recording \(recordingCounter)"
                guard let clipID = editor.addClip(buffer: buffer, name: name, to: targetTrack, at: startAt) else {
                    alertMessage = "The recording could not be added."
                    return
                }
                selectedClipID = clipID
                activeTrackID = trackID(forClip: clipID)
                selection = TimeRange(start: startAt, end: startAt + buffer.duration)
                playback.playhead = startAt + buffer.duration
                verifyState()
                bumpChange()
                toast = "Recording added (\(Timecode.seconds(buffer.duration)))"
            } catch {
                alertMessage = "Could not add the recording: \(error.localizedDescription)"
            }
        }
    }
}
