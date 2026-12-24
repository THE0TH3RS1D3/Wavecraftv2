import Foundation
import SwiftUI

/// One waveform lane. Draws the grid, clips, selection and playhead, and owns
/// the lane gestures: select by dragging, or move clips in Move mode.
struct TrackLaneView: View {
    @Bindable var store: EditorStore
    let track: Track

    private enum DragKind: Equatable {
        case none
        case selecting
        case moving
    }

    @State private var dragKind: DragKind = .none
    @State private var dragStartTime: Double = 0
    @State private var dragStartTrackIndex: Int = 0
    @State private var dragClipID: UUID?
    @State private var dragOriginalClipStart: Double = 0
    @State private var didMoveClip = false
    @State private var isDropTargeted = false

    private var accent: Color { WCTheme.clipColor(track.colorIndex) }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let height = geometry.size.height
            ZStack(alignment: .topLeading) {
                // The gesture lives on the background, so touches that land on
                // a trim handle or a drag grip never reach it. Clip bodies do
                // not hit-test, so dragging anywhere else on a clip selects it.
                LaneBackgroundView(store: store, accent: accent)
                    .frame(width: width, height: height)
                    .contentShape(Rectangle())
                    .gesture(laneGesture)

                ForEach(track.clips) { clip in
                    ClipContainerView(store: store, trackID: track.id, clip: clip, laneWidth: width)
                }

                if let selection = store.selection, store.selectionApplies(to: track.id) {
                    SelectionHighlightView(store: store,
                                           selection: selection,
                                           laneWidth: width,
                                           height: height)
                }

                PlayheadLineView(store: store, laneWidth: width, height: height)

                if isDropTargeted {
                    RoundedRectangle(cornerRadius: 12)
                        .stroke(WCTheme.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                        .frame(width: width, height: height)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: width, height: height, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .dropDestination(for: LaneDropItem.self) { items, location in
                handleDrop(items, location: location)
            } isTargeted: { targeted in
                isDropTargeted = targeted
            }
        }
        .frame(height: TimelineMetrics.rowHeight)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(track.name) track lane")
    }

    // MARK: - Gestures

    private var laneGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                if dragKind == .none {
                    guard store.canEdit else { return }
                    let startTime = store.time(atX: value.startLocation.x)
                    let hit = store.hitClip(at: startTime, inTrack: track.id)
                    dragStartTime = startTime
                    dragClipID = hit?.id
                    dragOriginalClipStart = hit?.startTime ?? 0
                    dragStartTrackIndex = store.trackIndex(track.id) ?? 0
                    didMoveClip = false

                    switch store.mode {
                    case .select:
                        dragKind = .selecting
                    case .move:
                        dragKind = hit == nil ? .selecting : .moving
                    }
                    if store.mode == .move, let hit {
                        store.selectClipByID(hit.id)
                    }
                }

                let dx = value.translation.width
                let dy = value.translation.height

                switch dragKind {
                case .selecting:
                    guard store.canEdit else { return }
                    guard abs(dx) > 3 || abs(dy) > 3 else { return }
                    let current = store.time(atX: value.location.x)
                    let raw = TimeRange(start: min(dragStartTime, current), end: max(dragStartTime, current))
                    if let clamped = store.clampedSelection(raw) {
                        store.setSelection(clamped, clipID: dragClipID, trackID: track.id)
                    }

                case .moving:
                    guard store.canEdit, let clipID = dragClipID else { return }
                    if !didMoveClip {
                        guard abs(dx) > 3 || abs(dy) > 3 else { return }
                        didMoveClip = true
                        store.beginInteractiveEdit("Move Clip")
                    }
                    let newStart = max(0, dragOriginalClipStart + Double(dx) / store.pixelsPerSecond)
                    let rowDelta = Int((dy / TimelineMetrics.rowPitch).rounded())
                    let trackCount = store.project.tracks.count
                    guard trackCount > 0 else { return }
                    let targetIndex = min(max(dragStartTrackIndex + rowDelta, 0), trackCount - 1)
                    let targetTrack = store.project.tracks[targetIndex]
                    store.liveMoveClip(clipID, toTrackID: targetTrack.id, startTime: newStart)

                case .none:
                    break
                }
            }
            .onEnded { value in
                let finishedKind = dragKind
                let didMove = didMoveClip
                let clipID = dragClipID
                let startTime = dragStartTime
                dragKind = .none
                didMoveClip = false
                dragClipID = nil
                dragOriginalClipStart = 0

                let distance = hypot(value.translation.width, value.translation.height)

                switch finishedKind {
                case .moving:
                    if didMove {
                        store.commitInteractiveEdit()
                    } else {
                        store.handleTap(at: startTime,
                                        clipID: clipID,
                                        trackID: clipID.flatMap { store.trackID(forClip: $0) } ?? track.id)
                    }

                case .selecting:
                    if distance < 4 {
                        store.handleTap(at: startTime, clipID: clipID, trackID: track.id)
                    } else if let selected = store.selection, selected.length < 0.02 {
                        store.clearSelection()
                    }

                case .none:
                    break
                }
            }
    }

    // MARK: - Drop handlers

    private func handleDrop(_ items: [LaneDropItem], location: CGPoint) -> Bool {
        guard store.canEdit else { return false }
        let time = max(0, store.time(atX: location.x))
        var clipTransfer: ClipTransfer?
        var files: [URL] = []
        for item in items {
            switch item {
            case .clip(let transfer):
                if clipTransfer == nil { clipTransfer = transfer }
            case .file(let file):
                files.append(file.url)
            }
        }

        var handled = false
        if let clipTransfer {
            store.dropClip(clipTransfer, onto: track.id, at: time)
            handled = true
        }
        if !files.isEmpty {
            store.importFiles(files, onto: track.id, at: time, cleanUpSources: true)
            handled = true
        }
        return handled
    }
}

// MARK: - Lane background

private struct LaneBackgroundView: View {
    @Bindable var store: EditorStore
    let accent: Color

    var body: some View {
        // Read observable values in body so the grid redraws on zoom and scroll.
        let pps = store.pixelsPerSecond
        let start = store.scrollTime
        let end = store.viewportEndTime

        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .fill(WCTheme.backgroundLift)
            RoundedRectangle(cornerRadius: 12)
                .fill(
                    LinearGradient(colors: [accent.opacity(0.065), accent.opacity(0.012)],
                                   startPoint: .top,
                                   endPoint: .bottom)
                )
            Canvas { context, size in
                let ticks = TimelineTicks.ticks(start: start, end: end, pixelsPerSecond: pps)

                for tick in ticks where tick.isMajor {
                    let x = CGFloat((tick.time - start) * pps)
                    var line = Path()
                    line.move(to: CGPoint(x: x, y: 0))
                    line.addLine(to: CGPoint(x: x, y: size.height))
                    context.stroke(line, with: .color(WCTheme.stroke.opacity(0.5)), lineWidth: 0.75)
                }

                var centre = Path()
                centre.move(to: CGPoint(x: 0, y: size.height / 2))
                centre.addLine(to: CGPoint(x: size.width, y: size.height / 2))
                context.stroke(centre, with: .color(accent.opacity(0.10)), lineWidth: 0.6)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(WCTheme.strokeSoft, lineWidth: 1)
        )
    }
}

// MARK: - Overlays

private struct SelectionHighlightView: View {
    @Bindable var store: EditorStore
    let selection: TimeRange
    let laneWidth: CGFloat
    let height: CGFloat

    var body: some View {
        let startX = max(0, store.x(for: selection.start))
        let endX = min(laneWidth, store.x(for: selection.end))
        if endX > startX {
            let width = endX - startX
            ZStack {
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.white.opacity(0.10))
                RoundedRectangle(cornerRadius: 4)
                    .stroke(WCTheme.accent, lineWidth: 1.2)
                HStack(spacing: 0) {
                    Rectangle().fill(WCTheme.accent).frame(width: 2)
                    Spacer(minLength: 0)
                    Rectangle().fill(WCTheme.accent).frame(width: 2)
                }
                .padding(.vertical, 4)
            }
            .frame(width: width, height: height - 8)
            .offset(x: startX, y: 4)
            .allowsHitTesting(false)
        }
    }
}

private struct PlayheadLineView: View {
    @Bindable var store: EditorStore
    let laneWidth: CGFloat
    let height: CGFloat

    var body: some View {
        let x = store.x(for: store.playback.playhead)
        if x >= -2, x <= laneWidth + 2 {
            Rectangle()
                .fill(WCTheme.amber)
                .frame(width: 1.5, height: height)
                .shadow(color: WCTheme.amber.opacity(0.45), radius: 3, x: 0, y: 0)
                .offset(x: x - 0.75, y: 0)
                .allowsHitTesting(false)
        }
    }
}
