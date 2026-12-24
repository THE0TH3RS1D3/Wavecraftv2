import Foundation
import SwiftUI

/// One timeline row: fixed track controls on the left, waveform lane on the right.
struct TrackRowView: View {
    @Bindable var store: EditorStore
    let trackID: UUID

    var body: some View {
        if let track = store.project.tracks.first(where: { $0.id == trackID }) {
            HStack(spacing: 0) {
                TrackHeaderView(store: store, track: track)
                    .frame(width: TimelineMetrics.sidebarWidth, height: TimelineMetrics.rowHeight)
                TrackLaneView(store: store, track: track)
                    .frame(maxWidth: .infinity)
                    .frame(height: TimelineMetrics.rowHeight)
            }
            .padding(.horizontal, TimelineMetrics.horizontalPadding)
            .frame(height: TimelineMetrics.rowHeight)
        }
    }
}

private struct TrackHeaderView: View {
    @Bindable var store: EditorStore
    let track: Track

    private var accent: Color { WCTheme.clipColor(track.colorIndex) }
    private var isActive: Bool { store.activeTrackID == track.id }
    private var hasAnySolo: Bool { store.project.tracks.contains(where: { $0.isSoloed }) }
    private var isAudible: Bool { hasAnySolo ? track.isSoloed : !track.isMuted }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(track.name)
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .foregroundStyle(WCTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 4) {
                TrackToggleButton(symbol: "speaker.slash.fill",
                                  isOn: track.isMuted,
                                  tint: WCTheme.amber,
                                  label: track.isMuted ? "Unmute \(track.name)" : "Mute \(track.name)") {
                    store.toggleMute(track.id)
                }
                .disabled(!store.canEdit)

                TrackToggleButton(symbol: "headphones",
                                  isOn: track.isSoloed,
                                  tint: WCTheme.accent,
                                  label: track.isSoloed ? "Unsolo \(track.name)" : "Solo \(track.name)") {
                    store.toggleSolo(track.id)
                }
                .disabled(!store.canEdit)
            }

            GainStrip(store: store, track: track, accent: accent)
                .frame(height: 14)

            Text(gainText)
                .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(WCTheme.textSecondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(width: TimelineMetrics.sidebarWidth, height: TimelineMetrics.rowHeight, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12).fill(accent.opacity(isActive ? 0.11 : 0.05)))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(isActive ? accent.opacity(0.55) : WCTheme.strokeSoft, lineWidth: isActive ? 1.3 : 1)
        )
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2)
                .fill(isAudible ? accent : WCTheme.textFaint)
                .frame(width: 3)
                .padding(.vertical, 11)
                .padding(.leading, 3)
        }
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .contextMenu {
            Button(role: .destructive) {
                store.removeTrack(track.id)
            } label: {
                Label("Delete Track", systemImage: "trash")
            }
            .disabled(!store.canEdit)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(track.name) track controls")
    }

    private var gainText: String {
        if track.gain <= 0.0005 {
            return "−∞ dB"
        }
        if abs(track.gain - 1) < 0.005 {
            return "0.0 dB"
        }
        return String(format: "%+.1f dB", 20 * log10(max(0.0001, track.gain)))
    }
}

private struct TrackToggleButton: View {
    let symbol: String
    let isOn: Bool
    let tint: Color
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(isOn ? WCTheme.background : WCTheme.textSecondary)
                .frame(width: 27, height: 22)
                .background(RoundedRectangle(cornerRadius: 6).fill(isOn ? tint : WCTheme.panelRaised))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(isOn ? tint.opacity(0.65) : WCTheme.strokeSoft, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// A 14-point-tall gain control. Dragging changes the track gain live inside
/// one undo transaction; double-tap with two fingers via VoiceOver works too.
private struct GainStrip: View {
    @Bindable var store: EditorStore
    let track: Track
    let accent: Color
    @State private var isDragging = false

    private let maximumGain: Float = 1.5

    var body: some View {
        GeometryReader { geometry in
            let width = max(1, geometry.size.width)
            let fraction = CGFloat(max(0, min(maximumGain, track.gain)) / maximumGain)
            let knobX = min(max(0, width * fraction - 5), max(0, width - 10))

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(WCTheme.stroke)
                    .frame(height: 4)
                Capsule()
                    .fill(track.gain > 0.001 ? accent : WCTheme.textFaint)
                    .frame(width: max(2, width * fraction), height: 4)
                Circle()
                    .fill(WCTheme.textPrimary)
                    .frame(width: 10, height: 10)
                    .shadow(color: Color.black.opacity(0.4), radius: 2, x: 0, y: 1)
                    .offset(x: knobX)
            }
            .frame(height: 14)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        guard store.canEdit else { return }
                        if !isDragging {
                            isDragging = true
                            store.beginInteractiveEdit("Adjust Gain")
                        }
                        let position = max(0, min(1, Double(value.location.x / width)))
                        store.liveSetTrackGain(track.id, Float(position) * maximumGain)
                    }
                    .onEnded { _ in
                        if isDragging {
                            store.commitInteractiveEdit()
                        }
                        isDragging = false
                    }
            )
            .accessibilityLabel("\(track.name) volume")
            .accessibilityValue("\(Int((track.gain * 100).rounded())) percent")
            .accessibilityAdjustableAction { direction in
                guard store.canEdit else { return }
                let step: Float = direction == .increment ? 0.1 : -0.1
                store.beginInteractiveEdit("Adjust Gain")
                store.liveSetTrackGain(track.id, max(0, min(maximumGain, track.gain + step)))
                store.commitInteractiveEdit()
            }
        }
        .frame(height: 14)
    }
}
