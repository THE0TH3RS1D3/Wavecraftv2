import SwiftUI

/// Tool mode, undo/redo, contextual editing actions, effects and a one-line hint.
struct EditorToolbar: View {
    @Bindable var store: EditorStore
    var compact: Bool = false

    var body: some View {
        if compact {
            compactBody
        } else {
            regularBody
        }
    }

    private var regularBody: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                ModePicker(store: store)
                Spacer(minLength: 6)
                historyButtons
            }
            .padding(.horizontal, 12)

            ScrollView(.horizontal, showsIndicators: false) {
                actionChips
                    .padding(.horizontal, 12)
            }
            .frame(height: 32)

            HStack(spacing: 6) {
                Image(systemName: store.recorder.isRecording ? "record.circle.fill" : "info.circle")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(store.recorder.isRecording ? WCTheme.danger : WCTheme.textFaint)
                Text(store.hintText)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(WCTheme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                Spacer(minLength: 4)
                if let selection = store.selection {
                    selectionBadge(selection)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 14)
        }
        .padding(.top, 6)
        .padding(.bottom, 5)
        .background(WCTheme.background)
    }

    private var compactBody: some View {
        HStack(spacing: 7) {
            ModePicker(store: store)
            historyButtons

            Rectangle()
                .fill(WCTheme.stroke)
                .frame(width: 1, height: 18)

            ScrollView(.horizontal, showsIndicators: false) {
                actionChips
                    .padding(.trailing, 10)
            }

            if let selection = store.selection {
                selectionBadge(selection)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(WCTheme.background)
    }

    private var historyButtons: some View {
        HStack(spacing: 8) {
            HistoryButton(symbol: "arrow.uturn.backward",
                          label: store.undoTitle.map { "Undo \($0)" } ?? "Undo",
                          enabled: store.canUndo && store.canEdit) {
                store.undo()
            }
            HistoryButton(symbol: "arrow.uturn.forward",
                          label: store.redoTitle.map { "Redo \($0)" } ?? "Redo",
                          enabled: store.canRedo && store.canEdit) {
                store.redo()
            }
        }
    }

    private var actionChips: some View {
        HStack(spacing: 6) {
            ActionChip(title: "Crop", symbol: "crop", enabled: store.canCrop) {
                store.cropSelection()
            }
            ActionChip(title: "Split", symbol: "rectangle.split.2x1", enabled: store.canSplit) {
                store.splitAtPlayhead()
            }
            ActionChip(title: "Delete", symbol: "trash", enabled: store.canDelete) {
                store.deleteSelection()
            }

            Rectangle()
                .fill(WCTheme.stroke)
                .frame(width: 1, height: 18)
                .padding(.horizontal, 2)

            ActionChip(title: "Copy", symbol: "doc.on.doc", enabled: store.canCopy) {
                store.copySelection()
            }
            ActionChip(title: "Cut", symbol: "scissors", enabled: store.canCut) {
                store.cutSelection()
            }
            ActionChip(title: "Paste", symbol: "doc.on.clipboard", enabled: store.canPaste) {
                store.pasteAtPlayhead()
            }

            Rectangle()
                .fill(WCTheme.stroke)
                .frame(width: 1, height: 18)
                .padding(.horizontal, 2)

            EffectsMenu(store: store)
        }
    }

    private func selectionBadge(_ selection: TimeRange) -> some View {
        Text(Timecode.display(selection.length))
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundStyle(WCTheme.accent)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(WCTheme.accent.opacity(0.12)))
    }
}

private struct ModePicker: View {
    @Bindable var store: EditorStore

    var body: some View {
        HStack(spacing: 2) {
            ForEach(EditorMode.allCases) { mode in
                let selected = store.mode == mode
                Button {
                    guard store.canEdit else { return }
                    store.mode = mode
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: mode.symbolName)
                            .font(.system(size: 10, weight: .bold))
                        Text(mode.title)
                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    }
                    .foregroundStyle(selected ? WCTheme.background : WCTheme.textSecondary)
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(RoundedRectangle(cornerRadius: 7).fill(selected ? WCTheme.accent : Color.clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(mode.title) tool")
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 9).fill(WCTheme.panel))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(WCTheme.stroke, lineWidth: 1))
        .opacity(store.canEdit ? 1 : 0.5)
    }
}

private struct HistoryButton: View {
    let symbol: String
    let label: String
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(enabled ? WCTheme.textPrimary : WCTheme.textFaint.opacity(0.55))
                .frame(width: 34, height: 32)
                .background(RoundedRectangle(cornerRadius: 9).fill(WCTheme.panel))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(WCTheme.stroke, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }
}

private struct ActionChip: View {
    let title: String
    let symbol: String
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .bold))
                Text(title)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(enabled ? WCTheme.textPrimary : WCTheme.textFaint.opacity(0.8))
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 9)
                    .fill(enabled ? WCTheme.panelRaised : WCTheme.panel.opacity(0.55))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .stroke(WCTheme.stroke.opacity(enabled ? 1 : 0.45), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(title)
    }
}

private struct EffectsMenu: View {
    @Bindable var store: EditorStore

    var body: some View {
        Menu {
            Button {
                store.applyEffect(.amplify(decibels: 3))
            } label: {
                Label("Amplify +3 dB", systemImage: "plus.circle")
            }
            Button {
                store.applyEffect(.amplify(decibels: -3))
            } label: {
                Label("Amplify −3 dB", systemImage: "minus.circle")
            }
            Button {
                store.applyEffect(.normalize(targetPeak: 0.891))
            } label: {
                Label("Normalize to −1 dB", systemImage: "waveform.path.ecg")
            }

            Divider()

            Button {
                store.applyEffect(.fadeIn)
            } label: {
                Label("Fade In", systemImage: "chart.line.uptrend.xyaxis")
            }
            Button {
                store.applyEffect(.fadeOut)
            } label: {
                Label("Fade Out", systemImage: "chart.line.downtrend.xyaxis")
            }
            Button {
                store.applyEffect(.reverse)
            } label: {
                Label("Reverse", systemImage: "arrow.uturn.left.circle")
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "wand.and.stars")
                    .font(.system(size: 10.5, weight: .bold))
                Text("Effects")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
            }
            .foregroundStyle(store.canApplyEffect ? WCTheme.accent : WCTheme.textFaint.opacity(0.8))
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(
                RoundedRectangle(cornerRadius: 9)
                    .fill(store.canApplyEffect ? WCTheme.accent.opacity(0.10) : WCTheme.panel.opacity(0.55))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .stroke(store.canApplyEffect ? WCTheme.accent.opacity(0.45) : WCTheme.stroke.opacity(0.45), lineWidth: 1)
            )
        }
        .disabled(!store.canApplyEffect)
        .accessibilityLabel("Effects")
    }
}
