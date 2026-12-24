import SwiftUI

/// Time ruler. Tap to move the playhead. Drag to select a time range on all
/// tracks, just like dragging in the Audacity ruler.
struct RulerView: View {
    @Bindable var store: EditorStore
    @State private var dragStartTime: Double?
    @State private var isSelectingRange = false

    var body: some View {
        GeometryReader { geometry in
            // Read observable values here (not inside the Canvas closure) so
            // SwiftUI redraws the ruler when zoom, scroll, selection or the
            // playhead changes.
            let pps = store.pixelsPerSecond
            let start = store.scrollTime
            let end = store.viewportEndTime
            let selection = store.selection
            let projectDuration = store.project.duration
            let playhead = store.playback.playhead

            Canvas { context, size in
                draw(context: &context,
                     size: size,
                     pps: pps,
                     start: start,
                     end: end,
                     selection: selection,
                     projectDuration: projectDuration,
                     playhead: playhead)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .contentShape(Rectangle())
            .gesture(rulerGesture)
            .accessibilityElement()
            .accessibilityLabel("Timeline ruler")
            .accessibilityValue("Playhead at \(Timecode.display(playhead))")
        }
        .frame(height: TimelineMetrics.rulerHeight)
        .background(WCTheme.background)
    }

    private func draw(context: inout GraphicsContext,
                      size: CGSize,
                      pps: Double,
                      start: Double,
                      end: Double,
                      selection: TimeRange?,
                      projectDuration: Double,
                      playhead: Double) {
        let ticks = TimelineTicks.ticks(start: start, end: end, pixelsPerSecond: pps)

        for tick in ticks {
            let x = CGFloat((tick.time - start) * pps)
            var tickPath = Path()
            tickPath.move(to: CGPoint(x: x, y: size.height))
            tickPath.addLine(to: CGPoint(x: x, y: size.height - (tick.isMajor ? 9 : 5)))
            context.stroke(tickPath,
                           with: .color(tick.isMajor ? WCTheme.textSecondary.opacity(0.75) : WCTheme.stroke),
                           lineWidth: tick.isMajor ? 1 : 0.75)

            if let label = tick.label {
                let text = Text(label)
                    .font(.system(size: 9, weight: .semibold, design: .monospaced))
                    .foregroundColor(tick.time <= projectDuration + 0.001 ? WCTheme.textSecondary : WCTheme.textFaint)
                context.draw(text, at: CGPoint(x: x + 3, y: 9), anchor: .leading)
            }
        }

        if let selection {
            let startX = max(0, CGFloat((selection.start - start) * pps))
            let endX = min(size.width, CGFloat((selection.end - start) * pps))
            if endX > startX {
                let rect = CGRect(x: startX, y: 0, width: endX - startX, height: size.height)
                context.fill(Path(rect), with: .color(WCTheme.accent.opacity(0.16)))
                var edges = Path()
                edges.move(to: CGPoint(x: startX, y: 0))
                edges.addLine(to: CGPoint(x: startX, y: size.height))
                edges.move(to: CGPoint(x: endX, y: 0))
                edges.addLine(to: CGPoint(x: endX, y: size.height))
                context.stroke(edges, with: .color(WCTheme.accent.opacity(0.9)), lineWidth: 1)
            }
        }

        var baseline = Path()
        baseline.move(to: CGPoint(x: 0, y: size.height - 0.5))
        baseline.addLine(to: CGPoint(x: size.width, y: size.height - 0.5))
        context.stroke(baseline, with: .color(WCTheme.stroke), lineWidth: 1)

        let headX = CGFloat((playhead - start) * pps)
        if headX >= -8, headX <= size.width + 8 {
            var marker = Path()
            marker.move(to: CGPoint(x: headX - 5, y: 0))
            marker.addLine(to: CGPoint(x: headX + 5, y: 0))
            marker.addLine(to: CGPoint(x: headX, y: 8))
            marker.closeSubpath()
            context.fill(marker, with: .color(WCTheme.amber))

            var line = Path()
            line.move(to: CGPoint(x: headX, y: 8))
            line.addLine(to: CGPoint(x: headX, y: size.height))
            context.stroke(line, with: .color(WCTheme.amber), lineWidth: 1.5)
        }
    }

    private var rulerGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                guard store.canEdit else { return }
                if dragStartTime == nil {
                    dragStartTime = store.time(atX: value.startLocation.x)
                    isSelectingRange = false
                }
                guard let start = dragStartTime else { return }
                guard abs(value.translation.width) > 4 else { return }

                isSelectingRange = true
                let current = store.time(atX: value.location.x)
                let raw = TimeRange(start: min(start, current), end: max(start, current))
                if let clamped = store.clampedSelection(raw) {
                    store.setSelection(clamped, clipID: nil, trackID: nil)
                }
            }
            .onEnded { value in
                defer {
                    dragStartTime = nil
                    isSelectingRange = false
                }
                guard store.canEdit else { return }
                if isSelectingRange {
                    if let selected = store.selection, selected.length < 0.02 {
                        store.clearSelection()
                    }
                } else {
                    let time = max(0, min(store.time(atX: value.location.x), store.project.duration))
                    store.clearClipSelection()
                    store.seek(to: time)
                }
            }
    }
}
