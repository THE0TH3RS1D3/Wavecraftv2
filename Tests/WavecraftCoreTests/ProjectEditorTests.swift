import XCTest
@testable import WavecraftCore

final class ProjectEditorTests: XCTestCase {
    private let testRate = 1_000.0

    // MARK: - Helpers

    private func constantBuffer(_ value: Float, seconds: Double, sampleRate: Double = 1_000) -> AudioBuffer {
        let frames = Int((seconds * sampleRate).rounded())
        let samples = [Float](repeating: value, count: frames)
        return AudioBuffer(left: samples, right: samples, sampleRate: sampleRate)
    }

    private func rampBuffer(seconds: Double, sampleRate: Double = 1_000) -> AudioBuffer {
        let frames = Int((seconds * sampleRate).rounded())
        let samples = (0..<frames).map { Float($0) / Float(max(1, frames - 1)) }
        return AudioBuffer(left: samples, right: samples, sampleRate: sampleRate)
    }

    private func makeEditor(tracks: [Track], sampleRate: Double? = nil) -> ProjectEditor {
        ProjectEditor(project: AudioProject(sampleRate: sampleRate ?? testRate, tracks: tracks))
    }

    private func sampleTime(_ editor: ProjectEditor, _ time: Double, channel: Int = 0) -> Float {
        let mix = AudioMath.render(project: editor.project)
        let frame = Int((time * mix.sampleRate).rounded())
        guard frame >= 0, frame < mix.frameCount else { return 0 }
        return channel == 0 ? mix.left[frame] : mix.right[frame]
    }

    // MARK: - Trim and crop

    func testTrimLeadingAndTrailingMovesSourceWindow() {
        let buffer = rampBuffer(seconds: 4)
        let clip = AudioClip(name: "Ramp", startTime: 2, buffer: buffer)
        var editor = makeEditor(tracks: [Track(name: "Track 1", colorIndex: 0, clips: [clip])])
        let clipID = clip.id

        XCTAssertTrue(editor.trimClip(id: clipID, leadingTo: 3.0))
        var edited = editor.project.tracks[0].clips[0]
        XCTAssertEqual(edited.startTime, 3.0, accuracy: 1e-9)
        XCTAssertEqual(edited.sourceStart, 1.0, accuracy: 1e-9)
        XCTAssertEqual(edited.duration, 3.0, accuracy: 1e-9)
        XCTAssertEqual(edited.endTime, 6.0, accuracy: 1e-9)
        XCTAssertTrue(edited.isTrimmed)

        XCTAssertTrue(editor.trimClip(id: clipID, trailingTo: 5.5))
        edited = editor.project.tracks[0].clips[0]
        XCTAssertEqual(edited.startTime, 3.0, accuracy: 1e-9)
        XCTAssertEqual(edited.duration, 2.5, accuracy: 1e-9)

        // Extending past the original buffer is clamped.
        XCTAssertTrue(editor.trimClip(id: clipID, leadingTo: 0.0))
        edited = editor.project.tracks[0].clips[0]
        XCTAssertEqual(edited.startTime, 2.0, accuracy: 1e-9)
        XCTAssertEqual(edited.sourceStart, 0.0, accuracy: 1e-9)
        XCTAssertEqual(edited.duration, 3.5, accuracy: 1e-9)

        XCTAssertTrue(editor.trimClip(id: clipID, trailingTo: 99.0))
        edited = editor.project.tracks[0].clips[0]
        XCTAssertEqual(edited.endTime, 6.0, accuracy: 1e-9)
        XCTAssertEqual(edited.sourceEnd, 4.0, accuracy: 1e-9)

        // The 0.05 second minimum length is enforced.
        XCTAssertTrue(editor.trimClip(id: clipID, trailingTo: 0.0))
        edited = editor.project.tracks[0].clips[0]
        XCTAssertEqual(edited.duration, ProjectEditor.minimumClipDuration, accuracy: 1e-9)

        // A trim that lands on the minimum length does not add an undo step.
        XCTAssertEqual(editor.undoTitle, "Trim Clip")
        XCTAssertFalse(editor.trimClip(id: clipID, trailingTo: -5))
    }

    func testCropSelectedClipLeavesOtherClipsAlone() {
        let clipA = AudioClip(name: "A", startTime: 0, buffer: rampBuffer(seconds: 4))
        let clipB = AudioClip(name: "B", startTime: 2, buffer: rampBuffer(seconds: 4))
        var editor = makeEditor(tracks: [
            Track(name: "One", colorIndex: 0, clips: [clipA]),
            Track(name: "Two", colorIndex: 1, clips: [clipB])
        ])

        XCTAssertTrue(editor.cropToRange(TimeRange(start: 1, end: 3), clipID: clipA.id))

        let croppedA = editor.project.tracks[0].clips[0]
        XCTAssertEqual(croppedA.startTime, 1.0, accuracy: 1e-9)
        XCTAssertEqual(croppedA.duration, 2.0, accuracy: 1e-9)
        XCTAssertEqual(croppedA.sourceStart, 1.0, accuracy: 1e-9)
        XCTAssertEqual(editor.project.tracks[1].clips[0], clipB)

        // Cropping the same clip again keeps the audio continuous.
        XCTAssertTrue(editor.cropToRange(TimeRange(start: 1.5, end: 2.25), clipID: clipA.id))
        let croppedAgain = editor.project.tracks[0].clips[0]
        XCTAssertEqual(croppedAgain.startTime, 1.5, accuracy: 1e-9)
        XCTAssertEqual(croppedAgain.duration, 0.75, accuracy: 1e-9)
        XCTAssertEqual(croppedAgain.sourceStart, 1.5, accuracy: 1e-9)

        XCTAssertNotNil(editor.undo())
        XCTAssertEqual(editor.project.tracks[0].clips[0], croppedA)
        XCTAssertNotNil(editor.undo())
        XCTAssertEqual(editor.project.tracks[0].clips[0], clipA)
        XCTAssertFalse(editor.canUndo)
    }

    func testCropWithoutClipTrimsEveryOverlappingClip() {
        let clipA = AudioClip(name: "A", startTime: 0, buffer: rampBuffer(seconds: 4))
        let clipB = AudioClip(name: "B", startTime: 2, buffer: rampBuffer(seconds: 4))
        var editor = makeEditor(tracks: [
            Track(name: "One", colorIndex: 0, clips: [clipA]),
            Track(name: "Two", colorIndex: 1, clips: [clipB])
        ])

        XCTAssertTrue(editor.cropToRange(TimeRange(start: 1, end: 3)))
        let newA = editor.project.tracks[0].clips[0]
        let newB = editor.project.tracks[1].clips[0]
        XCTAssertEqual(newA.startTime, 1.0, accuracy: 1e-9)
        XCTAssertEqual(newA.duration, 2.0, accuracy: 1e-9)
        XCTAssertEqual(newA.sourceStart, 1.0, accuracy: 1e-9)
        XCTAssertEqual(newB.startTime, 2.0, accuracy: 1e-9)
        XCTAssertEqual(newB.duration, 1.0, accuracy: 1e-9)
        XCTAssertEqual(newB.sourceStart, 0.0, accuracy: 1e-9)
    }

    func testCropOutsideClipIsANoOp() {
        let clip = AudioClip(name: "A", startTime: 5, buffer: rampBuffer(seconds: 2))
        var editor = makeEditor(tracks: [Track(name: "One", colorIndex: 0, clips: [clip])])
        XCTAssertFalse(editor.cropToRange(TimeRange(start: 0, end: 1), clipID: clip.id))
        XCTAssertFalse(editor.cropToRange(TimeRange(start: 0, end: 1)))
        XCTAssertEqual(editor.project.tracks[0].clips[0], clip)
        XCTAssertFalse(editor.canUndo)
    }

    // MARK: - Move and undo grouping

    func testMoveClipWithinAndAcrossTracks() {
        let clip = AudioClip(name: "A", startTime: 1, buffer: constantBuffer(0.2, seconds: 2))
        let other = AudioClip(name: "B", startTime: 0, buffer: constantBuffer(0.1, seconds: 1))
        var editor = makeEditor(tracks: [
            Track(name: "One", colorIndex: 0, clips: [clip]),
            Track(name: "Two", colorIndex: 1, clips: [other])
        ])

        XCTAssertTrue(editor.moveClip(id: clip.id, toTrackID: editor.project.tracks[0].id, startTime: 3))
        XCTAssertEqual(editor.project.tracks[0].clips[0].startTime, 3.0, accuracy: 1e-9)

        let trackTwoID = editor.project.tracks[1].id
        XCTAssertTrue(editor.moveClip(id: clip.id, toTrackID: trackTwoID, startTime: -4))
        XCTAssertTrue(editor.project.tracks[0].clips.isEmpty)
        XCTAssertEqual(editor.project.tracks[1].clips.count, 2)
        let movedClip = editor.project.tracks[1].clips.first { $0.id == clip.id }
        let untouchedClip = editor.project.tracks[1].clips.first { $0.id == other.id }
        XCTAssertNotNil(movedClip)
        XCTAssertNotNil(untouchedClip)
        XCTAssertEqual(movedClip?.startTime ?? -1, 0.0, accuracy: 1e-9)
        XCTAssertEqual(untouchedClip?.startTime ?? -1, 0.0, accuracy: 1e-9)

        XCTAssertFalse(editor.moveClip(id: clip.id, toTrackID: trackTwoID, startTime: 0))

        XCTAssertNotNil(editor.undo())
        XCTAssertEqual(editor.project.tracks[1].clips.count, 1)
        XCTAssertEqual(editor.project.tracks[1].clips[0].id, other.id)
        XCTAssertEqual(editor.project.tracks[0].clips[0].id, clip.id)
        XCTAssertEqual(editor.project.tracks[0].clips[0].startTime, 3.0, accuracy: 1e-9)
        XCTAssertNotNil(editor.undo())
        XCTAssertEqual(editor.project.tracks[0].clips[0].startTime, 1.0, accuracy: 1e-9)
        XCTAssertNotNil(editor.redo())
        XCTAssertEqual(editor.project.tracks[0].clips[0].startTime, 3.0, accuracy: 1e-9)
    }

    func testInteractiveTransactionCreatesOneUndoStep() {
        let clip = AudioClip(name: "A", startTime: 1, buffer: rampBuffer(seconds: 4))
        let original = clip
        var editor = makeEditor(tracks: [Track(name: "One", colorIndex: 0, clips: [clip])])
        let trackID = editor.project.tracks[0].id

        editor.beginEdit("Move Clip")
        for step in 1...20 {
            editor.moveClip(id: clip.id, toTrackID: trackID, startTime: 1 + Double(step) * 0.125)
        }
        editor.trimClip(id: clip.id, trailingTo: 6.0)
        editor.commitEdit()

        let finalStart = editor.project.tracks[0].clips[0].startTime
        let finalDuration = editor.project.tracks[0].clips[0].duration
        XCTAssertEqual(finalStart, 3.5, accuracy: 1e-9)
        XCTAssertEqual(finalDuration, 2.5, accuracy: 1e-9)

        XCTAssertEqual(editor.undo(), "Move Clip")
        XCTAssertEqual(editor.project.tracks[0].clips[0], original)
        XCTAssertFalse(editor.canUndo)
        XCTAssertEqual(editor.redo(), "Move Clip")
        XCTAssertEqual(editor.project.tracks[0].clips[0].startTime, finalStart, accuracy: 1e-9)
    }

    func testCancelledTransactionRestoresProject() {
        let clip = AudioClip(name: "A", startTime: 1, buffer: rampBuffer(seconds: 4))
        var editor = makeEditor(tracks: [Track(name: "One", colorIndex: 0, clips: [clip])])
        let trackID = editor.project.tracks[0].id

        editor.beginEdit("Move Clip")
        editor.moveClip(id: clip.id, toTrackID: trackID, startTime: 9)
        editor.cancelEdit()

        XCTAssertEqual(editor.project.tracks[0].clips[0], clip)
        XCTAssertFalse(editor.canUndo)
        XCTAssertFalse(editor.isEditing)
    }

    func testUnchangedTransactionAddsNoUndo() {
        let clip = AudioClip(name: "A", startTime: 1, buffer: rampBuffer(seconds: 4))
        var editor = makeEditor(tracks: [Track(name: "One", colorIndex: 0, clips: [clip])])
        let trackID = editor.project.tracks[0].id

        editor.beginEdit("Move Clip")
        editor.moveClip(id: clip.id, toTrackID: trackID, startTime: 8)
        editor.moveClip(id: clip.id, toTrackID: trackID, startTime: 1)
        editor.commitEdit()

        XCTAssertFalse(editor.canUndo)
        XCTAssertEqual(editor.project.tracks[0].clips[0], clip)
    }

    // MARK: - Delete, cut, copy, paste

    func testRippleDeleteClosesGapsAndMovesLaterAudio() {
        let trackOne = Track(name: "One", colorIndex: 0, clips: [
            AudioClip(name: "A", startTime: 0, buffer: constantBuffer(0.1, seconds: 2, sampleRate: 100)),
            AudioClip(name: "B", startTime: 4, buffer: constantBuffer(0.2, seconds: 2, sampleRate: 100)),
            AudioClip(name: "C", startTime: 7, buffer: constantBuffer(0.3, seconds: 1, sampleRate: 100))
        ])
        let trackTwo = Track(name: "Two", colorIndex: 1, clips: [
            AudioClip(name: "D", startTime: 0, buffer: constantBuffer(0.4, seconds: 10, sampleRate: 100))
        ])
        var editor = makeEditor(tracks: [trackOne, trackTwo], sampleRate: 100)

        XCTAssertTrue(editor.deleteRange(TimeRange(start: 1, end: 5)))

        let one = editor.project.tracks[0].clips
        XCTAssertEqual(one.map(\.startTime), [0, 1, 3])
        XCTAssertEqual(one.map(\.duration), [1, 1, 1])
        XCTAssertEqual(one[0].sourceStart, 0, accuracy: 1e-9)
        XCTAssertEqual(one[1].sourceStart, 1.0, accuracy: 1e-9)
        XCTAssertEqual(one[2].sourceStart, 0, accuracy: 1e-9)

        let two = editor.project.tracks[1].clips
        XCTAssertEqual(two.count, 2)
        XCTAssertEqual(two[0].startTime, 0, accuracy: 1e-9)
        XCTAssertEqual(two[0].duration, 1.0, accuracy: 1e-9)
        XCTAssertEqual(two[1].startTime, 1.0, accuracy: 1e-9)
        XCTAssertEqual(two[1].sourceStart, 5.0, accuracy: 1e-9)
        XCTAssertEqual(two[1].duration, 5.0, accuracy: 1e-9)
        XCTAssertEqual(editor.project.duration, 6.0, accuracy: 1e-9)

        // A=0.1, B=0.2, C=0.3, D=0.4. Check the joined audio.
        XCTAssertEqual(sampleTime(editor, 0.5), 0.5, accuracy: 1e-4)
        XCTAssertEqual(sampleTime(editor, 1.5), 0.6, accuracy: 1e-4)
        XCTAssertEqual(sampleTime(editor, 3.5), 0.7, accuracy: 1e-4)

        XCTAssertNotNil(editor.undo())
        XCTAssertEqual(editor.project.duration, 10.0, accuracy: 1e-9)
    }

    func testTrackWithoutAudioInSelectionDoesNotRipple() {
        let trackOne = Track(name: "One", colorIndex: 0, clips: [
            AudioClip(name: "A", startTime: 0, buffer: constantBuffer(0.2, seconds: 2)),
            AudioClip(name: "B", startTime: 5, buffer: constantBuffer(0.3, seconds: 2))
        ])
        let trackTwo = Track(name: "Two", colorIndex: 1, clips: [
            AudioClip(name: "C", startTime: 6, buffer: constantBuffer(0.1, seconds: 2))
        ])
        var editor = makeEditor(tracks: [trackOne, trackTwo])

        // The selection lies in a gap in both tracks, so nothing changes.
        XCTAssertFalse(editor.deleteRange(TimeRange(start: 3, end: 4)))
        XCTAssertEqual(editor.project.tracks[0].clips.map(\.startTime), [0, 5])
        XCTAssertEqual(editor.project.tracks[1].clips.map(\.startTime), [6])
        XCTAssertFalse(editor.canUndo)
    }

    func testDeleteInsideSelectedClipLeavesOtherClipsInPlace() {
        let selected = AudioClip(name: "Selected", startTime: 0, buffer: constantBuffer(0.2, seconds: 4))
        let later = AudioClip(name: "Later", startTime: 5, buffer: constantBuffer(0.3, seconds: 1))
        var editor = makeEditor(tracks: [Track(name: "One", colorIndex: 0, clips: [selected, later])])

        XCTAssertTrue(editor.deleteRange(TimeRange(start: 1, end: 2), clipID: selected.id))

        let clips = editor.project.tracks[0].clips
        XCTAssertEqual(clips.count, 3)
        XCTAssertEqual(clips[0].startTime, 0, accuracy: 1e-9)
        XCTAssertEqual(clips[0].duration, 1.0, accuracy: 1e-9)
        XCTAssertEqual(clips[1].startTime, 1.0, accuracy: 1e-9)
        XCTAssertEqual(clips[1].sourceStart, 2.0, accuracy: 1e-9)
        XCTAssertEqual(clips[1].duration, 2.0, accuracy: 1e-9)
        XCTAssertEqual(clips[2].startTime, 5.0, accuracy: 1e-9)
        XCTAssertEqual(clips[2].id, later.id)
    }

    func testCopyCutAndPasteKeepAudioSamples() {
        let source = rampBuffer(seconds: 2)
        let clip = AudioClip(name: "Ramp", startTime: 1, buffer: source)
        var editor = makeEditor(tracks: [Track(name: "One", colorIndex: 0, clips: [clip])])
        let trackID = editor.project.tracks[0].id

        XCTAssertTrue(editor.copy(range: TimeRange(start: 1.5, end: 2.0), clipID: clip.id))
        XCTAssertEqual(editor.clipboard?.buffer.duration ?? 0, 0.5, accuracy: 1e-9)
        XCTAssertEqual(editor.clipboard?.buffer.left.first ?? -1, source.left[500], accuracy: 1e-6)
        XCTAssertFalse(editor.canUndo, "Copy is not an undoable project edit")

        XCTAssertTrue(editor.cut(range: TimeRange(start: 1.5, end: 2.0), clipID: clip.id))
        XCTAssertEqual(editor.undoTitle, "Cut")
        let pieces = editor.project.tracks[0].clips
        XCTAssertEqual(pieces.count, 2)
        XCTAssertEqual(pieces[0].startTime, 1.0, accuracy: 1e-9)
        XCTAssertEqual(pieces[0].duration, 0.5, accuracy: 1e-9)
        XCTAssertEqual(pieces[1].startTime, 1.5, accuracy: 1e-9)
        XCTAssertEqual(pieces[1].sourceStart, 1.0, accuracy: 1e-9)
        XCTAssertEqual(pieces[1].duration, 1.0, accuracy: 1e-9)
        XCTAssertEqual(editor.clipboard?.buffer.left.first ?? -1, source.left[500], accuracy: 1e-6)

        XCTAssertNotNil(editor.paste(at: 4.0, to: trackID))
        let pasted = editor.project.tracks[0].clips.first { abs($0.startTime - 4.0) < 1e-9 }
        XCTAssertNotNil(pasted)
        XCTAssertEqual(pasted?.duration ?? 0, 0.5, accuracy: 1e-9)
        XCTAssertEqual(pasted?.buffer.left.first ?? -1, source.left[500], accuracy: 1e-6)
        XCTAssertNotEqual(pasted?.buffer.id, editor.clipboard?.buffer.id)

        let pastedID = pasted?.id
        XCTAssertNotNil(editor.paste(at: 5.0, to: trackID))
        let clips = editor.project.tracks[0].clips
        let firstPaste = clips.first { $0.id == pastedID }
        let secondPaste = clips.first { abs($0.startTime - 5.0) < 1e-9 }
        XCTAssertNotNil(firstPaste)
        XCTAssertNotNil(secondPaste)
        XCTAssertNotEqual(firstPaste?.buffer.id, secondPaste?.buffer.id)

        XCTAssertNotNil(editor.undo())
        XCTAssertNil(editor.project.tracks[0].clips.first { abs($0.startTime - 5.0) < 1e-9 })
        XCTAssertNotNil(editor.undo())
        XCTAssertEqual(editor.project.tracks[0].clips.count, 2)
        XCTAssertNotNil(editor.undo())
        XCTAssertEqual(editor.project.tracks[0].clips[0], clip)
    }

    func testCopyWithoutClipRendersAudibleMixAndPasteCreatesTrackWhenNeeded() {
        let first = Track(name: "One", colorIndex: 0, clips: [
            AudioClip(name: "A", startTime: 0, buffer: constantBuffer(0.2, seconds: 3))
        ])
        let second = Track(name: "Two", colorIndex: 1, isMuted: true, clips: [
            AudioClip(name: "B", startTime: 0, buffer: constantBuffer(0.3, seconds: 3))
        ])
        var editor = makeEditor(tracks: [first, second])

        XCTAssertTrue(editor.copy(range: TimeRange(start: 1, end: 2)))
        XCTAssertEqual(editor.clipboard?.buffer.duration ?? 0, 1.0, accuracy: 1e-9)
        XCTAssertEqual(editor.clipboard?.buffer.left.first ?? -1, 0.2, accuracy: 1e-5)

        let emptyEditorTrackID = UUID()
        XCTAssertNotNil(editor.paste(at: 0, to: emptyEditorTrackID))
        XCTAssertEqual(editor.project.tracks.count, 3)
        XCTAssertEqual(editor.project.tracks[2].name, "Pasted Audio")
        XCTAssertEqual(editor.project.tracks[2].clips.count, 1)
    }

    func testPasteWithoutClipboardIsANoOp() {
        let clip = AudioClip(name: "A", startTime: 0, buffer: rampBuffer(seconds: 1))
        var editor = makeEditor(tracks: [Track(name: "One", colorIndex: 0, clips: [clip])])
        XCTAssertNil(editor.paste(at: 1, to: editor.project.tracks[0].id))
        XCTAssertEqual(editor.project.tracks[0].clips.count, 1)
        XCTAssertFalse(editor.canUndo)
    }

    // MARK: - Split

    func testSplitAtPlayheadCreatesTwoContinuousClips() {
        let buffer = rampBuffer(seconds: 4)
        let clip = AudioClip(name: "Ramp", startTime: 1, buffer: buffer)
        var editor = makeEditor(tracks: [Track(name: "One", colorIndex: 0, clips: [clip])])

        let rightIDs = editor.split(at: 2.5, clipID: clip.id)
        XCTAssertEqual(rightIDs.count, 1)
        let clips = editor.project.tracks[0].clips
        XCTAssertEqual(clips.count, 2)
        XCTAssertEqual(clips[0].id, clip.id)
        XCTAssertEqual(clips[0].startTime, 1.0, accuracy: 1e-9)
        XCTAssertEqual(clips[0].duration, 1.5, accuracy: 1e-9)
        XCTAssertEqual(clips[0].sourceStart, 0.0, accuracy: 1e-9)
        XCTAssertEqual(clips[1].id, rightIDs[0])
        XCTAssertEqual(clips[1].startTime, 2.5, accuracy: 1e-9)
        XCTAssertEqual(clips[1].duration, 2.5, accuracy: 1e-9)
        XCTAssertEqual(clips[1].sourceStart, 1.5, accuracy: 1e-9)
        XCTAssertEqual(clips[0].buffer.id, clips[1].buffer.id)
        XCTAssertEqual(editor.undoTitle, "Split")

        XCTAssertNotNil(editor.undo())
        XCTAssertEqual(editor.project.tracks[0].clips[0], clip)
    }

    func testSplitWithoutClipSplitsEveryTrackAtTime() {
        let first = Track(name: "One", colorIndex: 0, clips: [
            AudioClip(name: "A", startTime: 0, buffer: rampBuffer(seconds: 4))
        ])
        let second = Track(name: "Two", colorIndex: 1, clips: [
            AudioClip(name: "B", startTime: 2, buffer: rampBuffer(seconds: 4))
        ])
        var editor = makeEditor(tracks: [first, second])

        let newIDs = editor.split(at: 2.5)
        XCTAssertEqual(newIDs.count, 2)
        XCTAssertEqual(editor.project.tracks[0].clips.map(\.startTime), [0, 2.5])
        XCTAssertEqual(editor.project.tracks[1].clips.map(\.startTime), [2, 2.5])
        XCTAssertEqual(editor.project.tracks[0].clips[1].sourceStart, 2.5, accuracy: 1e-9)
        XCTAssertEqual(editor.project.tracks[1].clips[1].sourceStart, 0.5, accuracy: 1e-9)
    }

    func testSplitAtClipEdgeIsANoOp() {
        let clip = AudioClip(name: "A", startTime: 1, buffer: rampBuffer(seconds: 2))
        var editor = makeEditor(tracks: [Track(name: "One", colorIndex: 0, clips: [clip])])
        XCTAssertTrue(editor.split(at: 1.001, clipID: clip.id).isEmpty)
        XCTAssertTrue(editor.split(at: 2.99, clipID: clip.id).isEmpty)
        XCTAssertTrue(editor.split(at: 9.0).isEmpty)
        XCTAssertEqual(editor.project.tracks[0].clips.count, 1)
        XCTAssertFalse(editor.canUndo)
    }

    // MARK: - Rendering

    func testRenderRespectsMuteSoloGainAndClampsPeaks() {
        let first = Track(name: "One", colorIndex: 0, clips: [
            AudioClip(name: "A", startTime: 0, buffer: constantBuffer(0.2, seconds: 1))
        ])
        let second = Track(name: "Two", colorIndex: 1, clips: [
            AudioClip(name: "B", startTime: 0, buffer: constantBuffer(0.3, seconds: 1))
        ])
        var editor = makeEditor(tracks: [first, second])
        let oneID = editor.project.tracks[0].id
        let twoID = editor.project.tracks[1].id

        XCTAssertEqual(sampleTime(editor, 0.5), 0.5, accuracy: 1e-5)

        editor.toggleMute(oneID)
        XCTAssertEqual(sampleTime(editor, 0.5), 0.3, accuracy: 1e-5)

        // Solo overrides mute, including the muted track's own mute flag.
        editor.toggleSolo(oneID)
        XCTAssertEqual(sampleTime(editor, 0.5), 0.2, accuracy: 1e-5)

        editor.toggleSolo(twoID)
        XCTAssertEqual(sampleTime(editor, 0.5), 0.5, accuracy: 1e-5)

        editor.setTrackGain(oneID, gain: 2.0)
        XCTAssertEqual(sampleTime(editor, 0.5), 0.7, accuracy: 1e-5)

        editor.setTrackGain(oneID, gain: 0.0)
        XCTAssertEqual(sampleTime(editor, 0.5), 0.3, accuracy: 1e-5)

        // Gain is clamped to 0...2.
        editor.setTrackGain(oneID, gain: 99)
        XCTAssertEqual(editor.project.tracks[0].gain, 2.0, accuracy: 1e-6)
        editor.toggleSolo(twoID)
        XCTAssertEqual(sampleTime(editor, 0.5), 0.4, accuracy: 1e-5)

        // Two loud tracks clamp at full scale instead of wrapping.
        let loudOne = Track(name: "Loud 1", colorIndex: 2, clips: [
            AudioClip(name: "L1", startTime: 0, buffer: constantBuffer(0.8, seconds: 1))
        ])
        let loudTwo = Track(name: "Loud 2", colorIndex: 3, clips: [
            AudioClip(name: "L2", startTime: 0, buffer: constantBuffer(0.8, seconds: 1))
        ])
        var loudEditor = makeEditor(tracks: [loudOne, loudTwo])
        loudEditor.setTrackGain(loudEditor.project.tracks[0].id, gain: 2.0)
        loudEditor.setTrackGain(loudEditor.project.tracks[1].id, gain: 2.0)
        XCTAssertEqual(sampleTime(loudEditor, 0.5), 1.0, accuracy: 1e-6)
    }

    func testRenderRangeAndPlacement() {
        let clip = AudioClip(name: "A", startTime: 2, buffer: constantBuffer(0.25, seconds: 2))
        let editor = makeEditor(tracks: [Track(name: "One", colorIndex: 0, clips: [clip])])

        let full = AudioMath.render(project: editor.project)
        XCTAssertEqual(full.duration, 4.0, accuracy: 1e-9)
        XCTAssertEqual(full.left[Int(1.5 * testRate)], 0.0, accuracy: 1e-6)
        XCTAssertEqual(full.left[Int(2.5 * testRate)], 0.25, accuracy: 1e-6)

        let middle = AudioMath.render(project: editor.project, range: TimeRange(start: 2.5, end: 3.5))
        XCTAssertEqual(middle.duration, 1.0, accuracy: 1e-9)
        XCTAssertTrue(middle.left.allSatisfy { abs($0 - 0.25) < 1e-6 })
        XCTAssertTrue(middle.right.allSatisfy { abs($0 - 0.25) < 1e-6 })

        // Ranges are clamped to the project bounds.
        let tail = AudioMath.render(project: editor.project, range: TimeRange(start: 3.5, end: 99))
        XCTAssertEqual(tail.duration, 0.5, accuracy: 1e-9)
        XCTAssertTrue(AudioMath.render(project: editor.project, range: TimeRange(start: 5, end: 6)).isEmpty)
        XCTAssertTrue(AudioMath.render(project: editor.project, range: TimeRange(start: -5, end: -1)).isEmpty)
    }

    func testRenderStopsAtBufferEndWhenClipIsLongerThanSource() {
        let short = constantBuffer(0.5, seconds: 0.5)
        // A malformed clip that claims more length than its buffer holds.
        var clip = AudioClip(name: "Short", startTime: 0, buffer: short)
        clip.duration = 2.0
        let editor = makeEditor(tracks: [Track(name: "One", colorIndex: 0, clips: [clip])])
        let mix = AudioMath.render(project: editor.project, range: TimeRange(start: 0, end: 2.0))
        XCTAssertEqual(mix.duration, 2.0, accuracy: 1e-9)
        XCTAssertEqual(mix.left[400], 0.5, accuracy: 1e-6)
        XCTAssertEqual(mix.left[600], 0.0, accuracy: 1e-6)
    }

    // MARK: - Effects

    func testAmplifyAndNormalize() {
        let clip = AudioClip(name: "Quiet", startTime: 0, buffer: constantBuffer(0.25, seconds: 1))
        let track = Track(name: "One", colorIndex: 0, clips: [clip])
        var editor = makeEditor(tracks: [track])

        XCTAssertTrue(editor.applyEffect(.amplify(decibels: 6), to: clip.id))
        XCTAssertEqual(editor.undoTitle, "Amplify +6 dB")
        var processed = editor.project.tracks[0].clips[0].buffer
        XCTAssertEqual(processed.left[10], 0.25 * Float(pow(10.0, 6.0 / 20.0)), accuracy: 1e-5)
        XCTAssertNotEqual(processed.id, clip.buffer.id)

        XCTAssertTrue(editor.applyEffect(.normalize(targetPeak: 0.891), to: clip.id))
        processed = editor.project.tracks[0].clips[0].buffer
        XCTAssertEqual(processed.left.max() ?? 0, 0.891, accuracy: 1e-5)

        // No-op effects do not add undo steps or change audio.
        let snapshot = editor.project
        XCTAssertFalse(editor.applyEffect(.amplify(decibels: 0), to: clip.id))
        XCTAssertEqual(editor.project, snapshot)

        let silence = Track(name: "Silence", colorIndex: 1, clips: [
            AudioClip(name: "Silent", startTime: 0, buffer: AudioBuffer.silence(seconds: 1, sampleRate: testRate))
        ])
        var silentEditor = makeEditor(tracks: [silence])
        XCTAssertFalse(silentEditor.applyEffect(.normalize(targetPeak: 0.891), to: silence.clips[0].id))
        XCTAssertFalse(silentEditor.canUndo)
    }

    func testFadeInFadeOutAndReverseRespectSelectionRange() {
        let buffer = constantBuffer(0.5, seconds: 1)
        let clip = AudioClip(name: "Tone", startTime: 0, buffer: buffer)
        var editor = makeEditor(tracks: [Track(name: "One", colorIndex: 0, clips: [clip])])

        XCTAssertTrue(editor.applyEffect(.fadeIn, to: clip.id, range: TimeRange(start: 0.25, end: 0.75)))
        var processed = editor.project.tracks[0].clips[0].buffer
        XCTAssertEqual(processed.left[0], 0.5, accuracy: 1e-6, "Audio before the selection is untouched")
        XCTAssertEqual(processed.left[250], 0.0, accuracy: 1e-6, "Fade starts at zero gain at the selection start")
        XCTAssertEqual(processed.left[500], 0.25, accuracy: 0.001)
        XCTAssertEqual(processed.left[749], 0.5, accuracy: 1e-6, "Fade reaches full gain at the selection end")
        XCTAssertEqual(processed.left[900], 0.5, accuracy: 1e-6, "Audio after the selection is untouched")

        XCTAssertTrue(editor.applyEffect(.fadeOut, to: clip.id, range: TimeRange(start: 0.25, end: 0.75)))
        processed = editor.project.tracks[0].clips[0].buffer
        XCTAssertEqual(processed.left[250], 0.0, accuracy: 1e-6)
        XCTAssertEqual(processed.left[500], 0.1247, accuracy: 0.002)
        XCTAssertEqual(processed.left[749], 0.0, accuracy: 1e-6)
        XCTAssertEqual(processed.left[900], 0.5, accuracy: 1e-6, "Audio after the selection is untouched")

        let sequence = AudioBuffer(left: [0.1, 0.2, 0.3, 0.4], right: [0.5, 0.6, 0.7, 0.8], sampleRate: 4)
        let reverseClip = AudioClip(name: "Seq", startTime: 0, buffer: sequence)
        var reverseEditor = makeEditor(tracks: [Track(name: "One", colorIndex: 0, clips: [reverseClip])], sampleRate: 4)
        XCTAssertTrue(reverseEditor.applyEffect(.reverse, to: reverseClip.id))
        let reversed = reverseEditor.project.tracks[0].clips[0].buffer
        XCTAssertEqual(reversed.left, [0.4, 0.3, 0.2, 0.1])
        XCTAssertEqual(reversed.right, [0.8, 0.7, 0.6, 0.5])
    }

    func testEffectOnOneSplitClipDoesNotChangeTheOther() {
        let source = rampBuffer(seconds: 2)
        let clip = AudioClip(name: "Ramp", startTime: 0, buffer: source)
        var editor = makeEditor(tracks: [Track(name: "One", colorIndex: 0, clips: [clip])])
        let rightIDs = editor.split(at: 1.0, clipID: clip.id)
        XCTAssertEqual(rightIDs.count, 1)

        XCTAssertTrue(editor.applyEffect(.reverse, to: clip.id))
        let left = editor.project.tracks[0].clips[0]
        let right = editor.project.tracks[0].clips[1]
        XCTAssertEqual(left.buffer.left.first, source.left[Int(1.0 * testRate) - 1])
        XCTAssertEqual(right.buffer, source, "The right clip still points at the untouched original buffer")
        XCTAssertNotEqual(left.buffer.id, right.buffer.id, "The processed clip got a new buffer identity")
    }

    func testEffectOnMissingClipAndOutsideRange() {
        let clip = AudioClip(name: "A", startTime: 0, buffer: constantBuffer(0.2, seconds: 1))
        var editor = makeEditor(tracks: [Track(name: "One", colorIndex: 0, clips: [clip])])
        XCTAssertFalse(editor.applyEffect(.fadeIn, to: UUID()))
        XCTAssertFalse(editor.canUndo)

        // A range outside the selected clip falls back to the whole clip.
        XCTAssertTrue(editor.applyEffect(.fadeIn, to: clip.id, range: TimeRange(start: 10, end: 11)))
        let processed = editor.project.tracks[0].clips[0].buffer
        XCTAssertEqual(processed.left.first ?? -1, 0.0, accuracy: 1e-6)
        XCTAssertEqual(processed.left.last ?? -1, 0.2, accuracy: 1e-6)
    }

    // MARK: - Tracks

    func testTrackAndClipManagement() {
        var editor = ProjectEditor(project: AudioProject(sampleRate: testRate))
        let firstID = editor.addTrack()
        let secondID = editor.addTrack(name: "Drums")
        let thirdID = editor.addTrack(name: "Drums")
        XCTAssertEqual(editor.project.tracks.map(\.name), ["Track 1", "Drums", "Drums 2"])
        XCTAssertEqual(editor.project.tracks.map(\.colorIndex), [0, 1, 2])
        XCTAssertEqual(editor.project.tracks.map(\.id), [firstID, secondID, thirdID])
        XCTAssertEqual(editor.undoTitle, "Add Track")

        editor.toggleMute(firstID)
        XCTAssertTrue(editor.project.tracks[0].isMuted)
        editor.toggleSolo(secondID)
        XCTAssertTrue(editor.project.tracks[1].isSoloed)
        editor.renameTrack(secondID, to: "  Beat  ")
        XCTAssertEqual(editor.project.tracks[1].name, "Beat")
        editor.renameTrack(secondID, to: "   ")
        XCTAssertEqual(editor.project.tracks[1].name, "Beat")

        editor.setTrackGain(firstID, gain: 0.5)
        XCTAssertEqual(editor.project.tracks[0].gain, 0.5, accuracy: 1e-6)

        editor.removeTrack(thirdID)
        XCTAssertEqual(editor.project.tracks.count, 2)
        XCTAssertEqual(editor.undoTitle, "Delete Track")
        XCTAssertNotNil(editor.undo())
        XCTAssertEqual(editor.project.tracks.count, 3)
        XCTAssertNotNil(editor.redo())
        XCTAssertEqual(editor.project.tracks.count, 2)

        let clipID = editor.addClip(buffer: constantBuffer(0.2, seconds: 1), name: "Voice", to: nil, at: 1)
        XCTAssertNotNil(clipID)
        XCTAssertEqual(editor.project.tracks.count, 3)
        XCTAssertEqual(editor.project.tracks[2].name, "Voice")
        XCTAssertEqual(editor.project.tracks[2].clips.count, 1)
        XCTAssertEqual(editor.project.tracks[2].clips[0].startTime, 1.0, accuracy: 1e-9)
    }

    func testAddEmptyBufferDoesNothing() {
        var editor = ProjectEditor(project: AudioProject(sampleRate: testRate))
        let empty = AudioBuffer(left: [], right: [], sampleRate: testRate)
        XCTAssertNil(editor.addClip(buffer: empty, name: "Empty", to: nil, at: 0))
        XCTAssertTrue(editor.project.tracks.isEmpty)
        XCTAssertFalse(editor.canUndo)
    }

    func testUndoHistoryIsCapped() {
        var editor = ProjectEditor(project: AudioProject(sampleRate: testRate))
        let trackID = editor.addTrack()
        let clipID = UUID()
        _ = clipID
        for index in 0..<(ProjectEditor.maximumUndoSteps + 10) {
            editor.renameTrack(trackID, to: "Name \(index)")
        }
        var undoCount = 0
        while editor.undo() != nil { undoCount += 1 }
        XCTAssertEqual(undoCount, ProjectEditor.maximumUndoSteps)
        XCTAssertTrue(editor.canRedo)
    }

    // MARK: - Waveform and time formatting

    func testWaveformEnvelope() {
        let left: [Float] = [0.1, -0.5, 0.2, 0.8]
        let right: [Float] = [-0.3, 0.4, -0.9, -0.1]

        let two = WaveformMath.envelope(left: left, right: right, startFrame: 0, frameCount: 4, buckets: 2)
        XCTAssertEqual(two.left[0], 0.5, accuracy: 1e-6)
        XCTAssertEqual(two.left[1], 0.8, accuracy: 1e-6)
        XCTAssertEqual(two.right[0], 0.4, accuracy: 1e-6)
        XCTAssertEqual(two.right[1], 0.9, accuracy: 1e-6)

        let slice = WaveformMath.envelope(left: left, right: right, startFrame: 2, frameCount: 2, buckets: 1)
        XCTAssertEqual(slice.left, [0.8])
        XCTAssertEqual(slice.right, [0.9])

        let outOfRange = WaveformMath.envelope(left: left, right: right, startFrame: 10, frameCount: 4, buckets: 3)
        XCTAssertEqual(outOfRange.left, [0, 0, 0])
        XCTAssertEqual(outOfRange.right, [0, 0, 0])

        let noBuckets = WaveformMath.envelope(left: left, right: right, startFrame: 0, frameCount: 4, buckets: 0)
        XCTAssertTrue(noBuckets.left.isEmpty)

        let manyBuckets = WaveformMath.envelope(left: left, right: right, startFrame: 0, frameCount: 4, buckets: 8)
        XCTAssertEqual(manyBuckets.left.count, 8)
        XCTAssertEqual(manyBuckets.right.max() ?? 0, 0.9, accuracy: 1e-6)
    }

    func testTimecodeFormatting() {
        XCTAssertEqual(Timecode.display(0), "0:00.00")
        XCTAssertEqual(Timecode.display(-3), "0:00.00")
        XCTAssertEqual(Timecode.display(65.432), "1:05.43")
        XCTAssertEqual(Timecode.display(59.999), "1:00.00")
        XCTAssertEqual(Timecode.display(3_661.5), "1:01:01.50")
        XCTAssertEqual(Timecode.display(5.0, decimals: 0), "0:05")
        XCTAssertEqual(Timecode.display(2.25, decimals: 1), "0:02.3")
        XCTAssertEqual(Timecode.range(TimeRange(start: 2, end: 5.5)), "0:02.00 – 0:05.50")
    }

    // MARK: - Manifest and demo

    func testManifestRoundTripThroughJSON() throws {
        let buffer = rampBuffer(seconds: 2)
        let clip = AudioClip(name: "Clip", startTime: 1, buffer: buffer, sourceStart: 0.25, duration: 1.0)
        let project = AudioProject(title: "Session", sampleRate: testRate, tracks: [
            Track(name: "One", colorIndex: 2, isMuted: true, isSoloed: false, gain: 0.75, clips: [clip]),
            Track(name: "Empty", colorIndex: 4)
        ])

        let manifest = SessionManifest(project: project)
        let data = try JSONEncoder().encode(manifest)
        let decoded = try JSONDecoder().decode(SessionManifest.self, from: data)
        XCTAssertEqual(decoded, manifest)
        XCTAssertEqual(decoded.version, SessionManifest.currentVersion)

        let rehydrated = decoded.rehydrate(buffers: [buffer.id: buffer])
        XCTAssertEqual(rehydrated, project)
    }

    func testManifestDropsClipsWithMissingMediaButKeepsTracks() {
        let buffer = rampBuffer(seconds: 1)
        let present = AudioClip(name: "Present", startTime: 0, buffer: buffer)
        let missing = AudioClip(name: "Missing", startTime: 3, buffer: rampBuffer(seconds: 1))
        let project = AudioProject(title: "Partial", sampleRate: testRate, tracks: [
            Track(name: "One", colorIndex: 0, clips: [present, missing])
        ])
        let manifest = SessionManifest(project: project)
        let restored = manifest.rehydrate(buffers: [buffer.id: buffer])
        XCTAssertEqual(restored.tracks.count, 1)
        XCTAssertEqual(restored.tracks[0].clips.count, 1)
        XCTAssertEqual(restored.tracks[0].clips[0].name, "Present")
    }

    func testDemoProjectIsArrangedAndAudible() {
        let project = DemoProject.make()
        XCTAssertEqual(project.tracks.count, 4)
        XCTAssertEqual(project.tracks.map(\.name), ["Drums", "Bass", "Chords", "Lead"])
        XCTAssertEqual(project.tracks.map(\.clips.count), [2, 2, 2, 2])
        XCTAssertEqual(project.sampleRate, 44_100)
        XCTAssertEqual(project.duration, 16.0, accuracy: 1e-9)
        XCTAssertEqual(project.tracks[3].clips.map(\.startTime), [4, 12])

        let mix = AudioMath.render(project: project)
        XCTAssertEqual(mix.duration, 16.0, accuracy: 1e-6)
        XCTAssertEqual(mix.frameCount, 16 * 44_100)

        let peak = max(mix.left.map(abs).max() ?? 0, mix.right.map(abs).max() ?? 0)
        XCTAssertGreaterThan(peak, 0.2)
        XCTAssertLessThanOrEqual(peak, 1.0)

        // The lead is silent in its two gaps.
        let leadOnly = AudioProject(sampleRate: project.sampleRate, tracks: [project.tracks[3]])
        let leadMix = AudioMath.render(project: leadOnly)
        let gapFrame = Int(1.0 * project.sampleRate)
        let activeFrame = Int(5.0 * project.sampleRate)
        let gapPeak = (0..<100).map { abs(leadMix.left[gapFrame + $0]) }.max() ?? 1
        let activePeak = (0..<100).map { abs(leadMix.left[activeFrame + $0]) }.max() ?? 0
        XCTAssertEqual(gapPeak, 0, accuracy: 1e-7)
        XCTAssertGreaterThan(activePeak, 0.005)
        XCTAssertEqual(leadMix.left.count, 16 * 44_100)
    }
}
