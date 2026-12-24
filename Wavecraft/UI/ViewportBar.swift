import SwiftUI

/// A compact overview strip. Drag anywhere on it to move the visible time
/// window; the minus, plus and Fit buttons change the zoom.
struct ViewportBar: View {
    @Bindable var store: EditorStore
    var compact: Bool = false

    var body: some View {
        HStack(spacing: compact ? 6 : 8) {
            ZoomButton(symbol: "minus", label: "Zoom out", enabled: store.zoom > 1.001) {
                store.zoomOut()
            }

            GeometryReader { geometry in
                let width = max(1, geometry.size.width)
                let fitSpan = max(0.001, store.fitSpan)
                let windowWidth = min(width, max(22, width * CGFloat(store.visibleSpan / fitSpan)))
                let travel = max(0, width - windowWidth)
                let maxScroll = max(0.000_1, fitSpan - store.visibleSpan)
                let progress: CGFloat = store.zoom <= 1.001 ? 0 : CGFloat(store.scrollTime / maxScroll)
                let windowX = min(max(0, travel * progress), travel)

                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(WCTheme.panel)

                    OverviewCanvas(store: store)
                        .clipShape(RoundedRectangle(cornerRadius: 7))

                    RoundedRectangle(cornerRadius: 7)
                        .fill(WCTheme.accent.opacity(0.15))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .stroke(WCTheme.accent.opacity(0.9), lineWidth: 1.2)
                        )
                        .frame(width: windowWidth, height: compact ? 24 : 26)
                        .offset(x: windowX)
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 7)
                        .stroke(WCTheme.strokeSoft, lineWidth: 1)
                )
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0, coordinateSpace: .local)
                        .onChanged { value in
                            let fraction = max(0, min(1, Double(value.location.x / width)))
                            store.setScrollTime(fraction * fitSpan - store.visibleSpan / 2)
                        }
                )
                .accessibilityElement()
                .accessibilityLabel("Timeline overview")
                .accessibilityValue("Showing \(Timecode.display(store.scrollTime)) to \(Timecode.display(store.viewportEndTime))")
            }
            .frame(height: compact ? 26 : 28)

            ZoomButton(symbol: "plus", label: "Zoom in", enabled: store.zoom < store.maximumZoom - 0.01) {
                store.zoomIn()
            }

            Button {
                store.fitTimeline()
            } label: {
                Text("Fit")
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(store.zoom > 1.001 ? WCTheme.textPrimary : WCTheme.textFaint)
                    .frame(width: 32, height: 28)
                    .background(RoundedRectangle(cornerRadius: 8).fill(WCTheme.panel))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(WCTheme.stroke, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .disabled(store.zoom <= 1.001)
            .accessibilityLabel("Fit whole project")
        }
        .padding(.horizontal, compact ? 10 : 12)
        .frame(height: compact ? 52 : 40)
        .background(WCTheme.background)
    }
}

private struct ZoomButton: View {
    let symbol: String
    let label: String
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .heavy))
                .foregroundStyle(enabled ? WCTheme.textPrimary : WCTheme.textFaint)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8).fill(WCTheme.panel))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(WCTheme.stroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

private struct OverviewCanvas: View {
    @Bindable var store: EditorStore

    var body: some View {
        // Read observable values in body so the overview redraws on project edits.
        let span = max(0.001, store.fitSpan)
        let tracks = store.project.tracks
        let selection = store.selection

        Canvas { context, size in
            let laneCount = max(1, tracks.count)
            let laneHeight = max(2, (size.height - 6) / CGFloat(laneCount))

            for (trackIndex, track) in tracks.enumerated() {
                let color = WCTheme.clipColor(track.colorIndex)
                let y = 3 + CGFloat(trackIndex) * laneHeight
                for clip in track.clips {
                    let x = CGFloat(clip.startTime / span) * size.width
                    let width = max(2, CGFloat(clip.duration / span) * size.width)
                    let rect = CGRect(x: x, y: y, width: width, height: max(2, laneHeight - 2))
                    context.fill(Path(roundedRect: rect, cornerRadius: 1.5),
                                 with: .color(color.opacity(track.isMuted ? 0.28 : 0.72)))
                }
            }

            if let selection {
                let x = CGFloat(selection.start / span) * size.width
                let width = max(2, CGFloat(selection.length / span) * size.width)
                let rect = CGRect(x: x, y: 0, width: width, height: size.height)
                context.fill(Path(rect), with: .color(WCTheme.accent.opacity(0.22)))
            }
        }
        .allowsHitTesting(false)
    }
}
