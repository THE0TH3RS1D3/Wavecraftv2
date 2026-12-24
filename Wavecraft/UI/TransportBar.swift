import SwiftUI

/// Bottom transport: skip to start, stop, play/pause, record, loop, skip to end.
struct TransportBar: View {
    @Bindable var store: EditorStore
    var compact: Bool = false

    private var stopEnabled: Bool {
        store.playback.isPlaying || store.recorder.isRecording
    }

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(WCTheme.strokeSoft)
                .frame(height: 1)

            HStack(spacing: 0) {
                TransportButton(symbol: "backward.end.fill",
                                label: "Go to start",
                                size: compact ? 30 : 36,
                                enabled: store.canEdit) {
                    store.skipToStart()
                }

                Spacer(minLength: 4)

                TransportButton(symbol: "stop.fill",
                                label: "Stop",
                                size: compact ? 30 : 38,
                                enabled: stopEnabled) {
                    store.stopTransport()
                }

                Spacer(minLength: 4)

                Group {
                    PlayButton(store: store, compact: compact)

                    Spacer(minLength: 4)

                    RecordButton(store: store, compact: compact)

                    Spacer(minLength: 4)

                    LoopButton(store: store, compact: compact)
                }

                Spacer(minLength: 4)

                TransportButton(symbol: "forward.end.fill",
                                label: "Go to end",
                                size: compact ? 30 : 36,
                                enabled: store.canEdit) {
                    store.skipToEnd()
                }
            }
            .padding(.horizontal, compact ? 10 : 16)
            .padding(.top, compact ? 3 : 9)
            .padding(.bottom, compact ? 4 : 7)
        }
        .background(
            LinearGradient(colors: [WCTheme.panel, WCTheme.background],
                           startPoint: .top,
                           endPoint: .bottom)
        )
    }
}

private struct TransportButton: View {
    let symbol: String
    let label: String
    let size: CGFloat
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size < 34 ? 10.5 : 12, weight: .bold))
                .foregroundStyle(enabled ? WCTheme.textPrimary : WCTheme.textFaint)
                .frame(width: size, height: size)
                .background(Circle().fill(WCTheme.panel))
                .overlay(Circle().stroke(WCTheme.stroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.6)
        .accessibilityLabel(label)
    }
}

private struct PlayButton: View {
    @Bindable var store: EditorStore
    var compact: Bool = false

    private var isPlaying: Bool { store.playback.isPlaying }
    private var isEnabled: Bool { store.canEdit && !store.project.isEmpty }

    var body: some View {
        let buttonSize: CGFloat = compact ? 44 : 56

        Button {
            store.togglePlay()
        } label: {
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: isPlaying
                                ? [WCTheme.amber, Color(hex: 0xE09B2D)]
                                : [WCTheme.accent, WCTheme.accentDeep],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: compact ? 17 : 21, weight: .black))
                    .foregroundStyle(WCTheme.background)
                    .offset(x: isPlaying ? 0 : 2)
            }
            .frame(width: buttonSize, height: buttonSize)
            .shadow(color: (isPlaying ? WCTheme.amber : WCTheme.accent).opacity(0.28),
                    radius: compact ? 6 : 10, x: 0, y: compact ? 3 : 4)
            .opacity(isEnabled ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(isPlaying ? "Pause" : "Play")
    }
}

private struct RecordButton: View {
    @Bindable var store: EditorStore
    var compact: Bool = false

    var body: some View {
        let recording = store.recorder.isRecording
        let preparing = store.isPreparingRecording
        let buttonSize: CGFloat = compact ? 34 : 42
        let dotSize: CGFloat = compact ? 14 : 18
        let stopSize: CGFloat = compact ? 12 : 15

        Button {
            store.toggleRecording()
        } label: {
            ZStack {
                Circle()
                    .fill(recording ? WCTheme.danger.opacity(0.22) : WCTheme.panel)
                Circle()
                    .stroke(recording ? WCTheme.danger : WCTheme.stroke, lineWidth: recording ? 2 : 1.2)

                if preparing {
                    ProgressView()
                        .controlSize(.mini)
                        .tint(WCTheme.danger)
                } else if recording {
                    RoundedRectangle(cornerRadius: compact ? 3 : 4)
                        .fill(WCTheme.danger)
                        .frame(width: stopSize, height: stopSize)
                } else {
                    Circle()
                        .fill(WCTheme.danger)
                        .frame(width: dotSize, height: dotSize)
                }
            }
            .frame(width: buttonSize, height: buttonSize)
            .opacity(store.canEdit || recording || preparing ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .disabled((!store.canEdit && !recording) || preparing)
        .accessibilityLabel(recording ? "Stop recording" : "Record")
    }
}

private struct LoopButton: View {
    @Bindable var store: EditorStore
    var compact: Bool = false

    var body: some View {
        let isOn = store.playback.loopEnabled
        let buttonSize: CGFloat = compact ? 32 : 38

        Button {
            store.toggleLoop()
        } label: {
            Image(systemName: "repeat")
                .font(.system(size: compact ? 12 : 14, weight: .bold))
                .foregroundStyle(isOn ? WCTheme.background : WCTheme.textSecondary)
                .frame(width: buttonSize, height: buttonSize)
                .background(Circle().fill(isOn ? WCTheme.accent : WCTheme.panel))
                .overlay(Circle().stroke(isOn ? WCTheme.accent : WCTheme.stroke, lineWidth: 1.2))
        }
        .buttonStyle(.plain)
        .disabled(!store.canEdit)
        .opacity(store.canEdit ? 1 : 0.45)
        .accessibilityLabel(isOn ? "Turn loop off" : "Turn loop on")
    }
}
