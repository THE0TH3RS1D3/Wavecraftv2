import CoreTransferable
import Foundation
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let wavecraftClip = UTType(exportedAs: "com.wavecraft.editor.clip", conformingTo: .data)
}

/// Payload used when a clip grip is dragged to another time or track.
struct ClipTransfer: Codable, Transferable {
    var clipID: UUID
    var grabOffset: Double

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .wavecraftClip)
    }
}

/// An audio file dropped from the Files app. The Files app does not hand out a
/// plain URL through Transferable, so the file is copied into the app's
/// temporary folder while the drop is being received.
struct DroppedAudioFile: Transferable, Sendable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .audio, importing: { received in
            try Self.copyIntoDropFolder(received)
        })
    }

    private static func copyIntoDropFolder(_ received: ReceivedTransferredFile) throws -> DroppedAudioFile {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory
            .appendingPathComponent("WavecraftDrops", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appendingPathComponent(received.file.lastPathComponent)
        do {
            try manager.copyItem(at: received.file, to: destination)
        } catch {
            try? manager.removeItem(at: folder)
            throw error
        }
        return DroppedAudioFile(url: destination)
    }
}

/// The single payload type accepted by lanes and the empty timeline. A lane
/// accepts both an in-app clip drag and audio files from Files through one
/// drop destination; stacking two drop destinations can hide one of them.
enum LaneDropItem: Transferable {
    case clip(ClipTransfer)
    case file(DroppedAudioFile)

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(importing: { (transfer: ClipTransfer) in
            LaneDropItem.clip(transfer)
        })
        ProxyRepresentation(importing: { (file: DroppedAudioFile) in
            LaneDropItem.file(file)
        })
    }
}

struct ClipDragPreview: View {
    let name: String
    let accent: Color

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "waveform")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(accent)
            VStack(alignment: .leading, spacing: 1) {
                Text(name)
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundStyle(WCTheme.textPrimary)
                    .lineLimit(1)
                Text("Drop on a track")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(WCTheme.textSecondary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 10).fill(WCTheme.panelHigh))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(accent.opacity(0.8), lineWidth: 1))
    }
}

/// Positions a clip on its lane. The body ignores touches, so the lane can
/// handle selection and moving. Only the trim handles and drag grip hit-test.
struct ClipContainerView: View {
    @Bindable var store: EditorStore
    let trackID: UUID
    let clip: AudioClip
    let laneWidth: CGFloat

    var body: some View {
        let pps = store.pixelsPerSecond
        let rawX = store.x(for: clip.startTime)
        let clipWidth = max(6, CGFloat(clip.duration * pps))
        let accent = WCTheme.clipColor(store.project.tracks.first(where: { $0.id == trackID })?.colorIndex ?? 0)
        let selected = store.selectedClipID == clip.id
        let handleWidth: CGFloat = clipWidth < 58 ? max(9, clipWidth * 0.22) : 18
        let gripWidth: CGFloat = clipWidth < 72 ? min(20, max(14, clipWidth - handleWidth * 2)) : 24
        let gripX: CGFloat = clipWidth < 72 ? max(0, (clipWidth - gripWidth) / 2) : 5
        let showsTitle = clipWidth > 88

        if rawX + clipWidth >= -2, rawX <= laneWidth + 2 {
            ZStack(alignment: .topLeading) {
                ClipBodyView(clip: clip,
                             accent: accent,
                             isSelected: selected,
                             handleWidth: handleWidth,
                             showsTitle: showsTitle)
                    .frame(width: clipWidth, height: TimelineMetrics.clipHeight)
                    .allowsHitTesting(false)

                HStack(spacing: 0) {
                    TrimHandleView(store: store,
                                   clipID: clip.id,
                                   edge: .leading,
                                   isSelected: selected,
                                   hitWidth: handleWidth,
                                   hitHeight: TimelineMetrics.clipHeight)
                    Spacer(minLength: 0)
                    TrimHandleView(store: store,
                                   clipID: clip.id,
                                   edge: .trailing,
                                   isSelected: selected,
                                   hitWidth: handleWidth,
                                   hitHeight: TimelineMetrics.clipHeight)
                }
                .frame(width: clipWidth, height: TimelineMetrics.clipHeight)

                ClipDragGrip(clip: clip, accent: accent)
                    .frame(width: gripWidth, height: 20)
                    .offset(x: gripX, y: 5)
            }
            .frame(width: clipWidth, height: TimelineMetrics.clipHeight, alignment: .topLeading)
            .offset(x: rawX, y: TimelineMetrics.clipTop)
        }
    }
}

// MARK: - Waveform body

private struct ClipBodyView: View {
    let clip: AudioClip
    let accent: Color
    let isSelected: Bool
    let handleWidth: CGFloat
    let showsTitle: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, size in
                draw(context: &context, size: size)
            }

            if showsTitle {
                Text(clip.name)
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .foregroundStyle(WCTheme.textPrimary.opacity(0.96))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, 33)
                    .padding(.trailing, handleWidth + 6)
                    .padding(.top, 6)

                Text(Timecode.display(clip.duration, decimals: 1))
                    .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(WCTheme.textPrimary.opacity(0.72))
                    .padding(.trailing, handleWidth + 5)
                    .padding(.bottom, 5)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
        }
    }

    private func draw(context: inout GraphicsContext, size: CGSize) {
        let bounds = CGRect(origin: .zero, size: size)
        let clipPath = Path(roundedRect: bounds.insetBy(dx: 0.75, dy: 0.75), cornerRadius: 9)
        context.fill(clipPath, with: .linearGradient(
            Gradient(colors: [accent.opacity(isSelected ? 0.44 : 0.32),
                              accent.opacity(isSelected ? 0.21 : 0.13)]),
            startPoint: CGPoint(x: 0, y: 0),
            endPoint: CGPoint(x: 0, y: size.height)
        ))
        context.clip(to: clipPath)

        let topShade = CGRect(x: 0, y: 0, width: size.width, height: 24)
        context.fill(Path(topShade), with: .linearGradient(
            Gradient(colors: [accent.opacity(0.30), accent.opacity(0.0)]),
            startPoint: CGPoint(x: 0, y: 0),
            endPoint: CGPoint(x: 0, y: topShade.height)
        ))

        let sampleRate = clip.buffer.sampleRate
        let startFrame = max(0, min(clip.buffer.frameCount, Int((clip.sourceStart * sampleRate).rounded())))
        let available = max(0, clip.buffer.frameCount - startFrame)
        let frameCount = min(available, max(0, Int((clip.duration * sampleRate).rounded())))
        let bucketCount = max(1, Int(size.width / 2.5))
        let envelope = WaveformMath.envelope(left: clip.buffer.left,
                                             right: clip.buffer.right,
                                             startFrame: startFrame,
                                             frameCount: frameCount,
                                             buckets: bucketCount)

        let waveTop: CGFloat = 23
        let waveBottom: CGFloat = size.height - 7
        let middle = (waveTop + waveBottom) / 2
        let halfHeight = max(1, (waveBottom - waveTop) / 2 - 2)

        var leftPath = Path()
        var rightPath = Path()
        for bucket in 0..<bucketCount {
            let x = (CGFloat(bucket) + 0.5) * size.width / CGFloat(bucketCount)
            let ampLeft = CGFloat(envelope.left[bucket]) * halfHeight
            let ampRight = CGFloat(envelope.right[bucket]) * halfHeight
            leftPath.move(to: CGPoint(x: x, y: middle - 1.2))
            leftPath.addLine(to: CGPoint(x: x, y: middle - 1.2 - max(0.7, ampLeft)))
            rightPath.move(to: CGPoint(x: x, y: middle + 1.2))
            rightPath.addLine(to: CGPoint(x: x, y: middle + 1.2 + max(0.7, ampRight)))
        }

        let barWidth = min(1.6, max(0.8, size.width / CGFloat(bucketCount) * 0.62))
        let waveStyle = StrokeStyle(lineWidth: barWidth, lineCap: .round)
        context.stroke(leftPath, with: .color(accent.opacity(0.96)), style: waveStyle)
        context.stroke(rightPath, with: .color(accent.opacity(0.66)), style: waveStyle)

        var centre = Path()
        centre.move(to: CGPoint(x: 6, y: middle))
        centre.addLine(to: CGPoint(x: max(6, size.width - 6), y: middle))
        context.stroke(centre, with: .color(accent.opacity(0.25)), lineWidth: 0.6)

        let border = Path(roundedRect: bounds.insetBy(dx: 1.25, dy: 1.25), cornerRadius: 8)
        context.stroke(border,
                       with: .color(isSelected ? Color.white.opacity(0.92) : accent.opacity(0.70)),
                       lineWidth: isSelected ? 1.8 : 1.2)
    }
}

// MARK: - Trim handles

private enum TrimEdge: Equatable {
    case leading
    case trailing
}

private struct TrimHandleView: View {
    @Bindable var store: EditorStore
    let clipID: UUID
    let edge: TrimEdge
    let isSelected: Bool
    let hitWidth: CGFloat
    let hitHeight: CGFloat

    @State private var isDragging = false
    @State private var baseStart: Double = 0
    @State private var baseEnd: Double = 0

    var body: some View {
        ZStack {
            Capsule()
                .fill(isDragging ? WCTheme.accent : Color.white.opacity(isSelected ? 0.92 : 0.52))
                .frame(width: 3, height: 30)
                .shadow(color: Color.black.opacity(0.35), radius: 2, x: 0, y: 1)
        }
        .frame(width: hitWidth, height: hitHeight)
        .contentShape(Rectangle())
        .gesture(trimGesture)
        .accessibilityLabel(edge == .leading ? "Trim start of clip" : "Trim end of clip")
        .accessibilityHint("Drag left or right to crop this clip.")
    }

    private var trimGesture: some Gesture {
        // Global coordinates keep the gesture stable while the clip resizes.
        DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .onChanged { value in
                guard store.canEdit else { return }
                if !isDragging {
                    guard let clip = store.clip(id: clipID) else { return }
                    isDragging = true
                    baseStart = clip.startTime
                    baseEnd = clip.endTime
                    store.selectClipByID(clipID)
                    store.beginInteractiveEdit("Trim Clip")
                }
                let delta = Double(value.translation.width) / store.pixelsPerSecond
                switch edge {
                case .leading:
                    store.liveTrimClip(clipID, leadingTo: baseStart + delta)
                case .trailing:
                    store.liveTrimClip(clipID, trailingTo: baseEnd + delta)
                }
            }
            .onEnded { _ in
                if isDragging {
                    store.commitInteractiveEdit()
                }
                isDragging = false
            }
    }
}

// MARK: - System drag and drop grip

private struct ClipDragGrip: View {
    let clip: AudioClip
    let accent: Color

    var body: some View {
        Image(systemName: "line.3.horizontal")
            .font(.system(size: 9, weight: .black))
            .foregroundStyle(WCTheme.background.opacity(0.9))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.white.opacity(0.88)))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.white.opacity(0.5), lineWidth: 0.6))
            .contentShape(Rectangle())
            .draggable(ClipTransfer(clipID: clip.id, grabOffset: 0)) {
                ClipDragPreview(name: clip.name, accent: accent)
            }
            .accessibilityLabel("Drag \(clip.name) to move it")
            .accessibilityHint("Touch and hold, then drag to another time or track.")
    }
}
