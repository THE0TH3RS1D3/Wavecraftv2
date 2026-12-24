import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct BusyOverlay: View {
    let text: String

    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView()
                    .controlSize(.regular)
                    .tint(WCTheme.accent)
                Text(text)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(WCTheme.textPrimary)
            }
            .padding(.horizontal, 26)
            .padding(.vertical, 20)
            .background(RoundedRectangle(cornerRadius: 16).fill(WCTheme.panelRaised))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(WCTheme.stroke, lineWidth: 1))
            .shadow(color: Color.black.opacity(0.4), radius: 20, x: 0, y: 10)
        }
    }
}

struct ToastOverlay: View {
    @Bindable var store: EditorStore

    var body: some View {
        VStack {
            Spacer()
            if let toast = store.toast {
                Text(toast)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(WCTheme.textPrimary)
                    .lineLimit(1)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Capsule().fill(WCTheme.panelHigh))
                    .overlay(Capsule().stroke(WCTheme.stroke, lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.35), radius: 10, x: 0, y: 5)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 84)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.32, dampingFraction: 0.82), value: store.toast)
        .allowsHitTesting(false)
    }
}

struct EmptyTimelineView: View {
    @Bindable var store: EditorStore
    let onImport: () -> Void
    var compact: Bool = false
    @State private var isDropTargeted = false

    private var iconSize: CGFloat { compact ? 54 : 86 }
    private var buttonHeight: CGFloat { compact ? 32 : 40 }

    var body: some View {
        VStack(spacing: compact ? 8 : 16) {
            ZStack {
                Circle()
                    .fill(WCTheme.accent.opacity(0.10))
                    .frame(width: iconSize, height: iconSize)
                Circle()
                    .stroke(WCTheme.accent.opacity(0.30),
                            style: StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                    .frame(width: iconSize, height: iconSize)
                Image(systemName: "waveform")
                    .font(.system(size: compact ? 21 : 32, weight: .semibold))
                    .foregroundStyle(WCTheme.accent)
            }

            VStack(spacing: compact ? 3 : 6) {
                Text("Start with audio")
                    .font(.system(size: compact ? 16 : 21, weight: .bold, design: .rounded))
                    .foregroundStyle(WCTheme.textPrimary)
                Text("Drop audio files here, import from Files, or record with the microphone.")
                    .font(.system(size: compact ? 11.5 : 12.5, weight: .medium))
                    .foregroundStyle(WCTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 10)

            HStack(spacing: compact ? 8 : 10) {
                Button {
                    onImport()
                } label: {
                    Label("Import Audio", systemImage: "square.and.arrow.down")
                        .font(.system(size: compact ? 12 : 13, weight: .bold, design: .rounded))
                        .foregroundStyle(WCTheme.background)
                        .padding(.horizontal, compact ? 12 : 15)
                        .frame(height: buttonHeight)
                        .background(Capsule().fill(WCTheme.accent))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Import audio")

                Button {
                    store.toggleRecording()
                } label: {
                    Label("Record", systemImage: "mic.fill")
                        .font(.system(size: compact ? 12 : 13, weight: .bold, design: .rounded))
                        .foregroundStyle(WCTheme.textPrimary)
                        .padding(.horizontal, compact ? 12 : 15)
                        .frame(height: buttonHeight)
                        .background(Capsule().fill(WCTheme.panelRaised))
                        .overlay(Capsule().stroke(WCTheme.stroke, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(!store.canEdit)
                .accessibilityLabel("Record audio")
            }

            Button {
                store.loadDemo()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "sparkles")
                        .font(.system(size: compact ? 10 : 11, weight: .bold))
                    Text("Try the demo session")
                        .font(.system(size: compact ? 11 : 12, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(WCTheme.accent)
                .padding(.vertical, compact ? 2 : 4)
            }
            .buttonStyle(.plain)
            .disabled(!store.canEdit)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, compact ? 14 : 22)
        .background(RoundedRectangle(cornerRadius: 18).fill(WCTheme.background.opacity(0.94)))
        .overlay(
            RoundedRectangle(cornerRadius: 18)
                .stroke(isDropTargeted ? WCTheme.accent : WCTheme.strokeSoft,
                        style: StrokeStyle(lineWidth: isDropTargeted ? 2 : 1,
                                           dash: isDropTargeted ? [7, 5] : []))
        )
        .padding(.horizontal, 10)
        .padding(.top, compact ? 2 : 4)
        .padding(.bottom, compact ? 4 : 10)
        .dropDestination(for: LaneDropItem.self) { items, _ in
            let files = items.compactMap { item -> URL? in
                if case .file(let file) = item { return file.url }
                return nil
            }
            guard !files.isEmpty else { return false }
            store.importFiles(files, cleanUpSources: true)
            return true
        } isTargeted: { targeted in
            isDropTargeted = targeted
        }
    }
}

// MARK: - Audio file picker

/// Presents the UIKit document picker for audio files. SwiftUI's fileImporter
/// can stay open and never return a picked file on some iPhones. Copy mode
/// hands the app a readable copy of each picked file.
@MainActor
final class AudioFilePicker: NSObject, UIDocumentPickerDelegate {
    private static let contentTypes: [UTType] = {
        var types: [UTType] = [.audio, .mp3, .mpeg4Audio, .wav, .aiff]
        if let flac = UTType(filenameExtension: "flac") {
            types.append(flac)
        }
        return types
    }()

    private var onPick: (@MainActor ([URL]) -> Void)?
    private var onCancel: (@MainActor () -> Void)?
    private var onFailure: (@MainActor () -> Void)?

    func present(onPick: @escaping @MainActor ([URL]) -> Void,
                 onCancel: @escaping @MainActor () -> Void,
                 onFailure: @escaping @MainActor () -> Void) {
        guard let host = Self.topViewController() else {
            onFailure()
            return
        }
        self.onPick = onPick
        self.onCancel = onCancel
        self.onFailure = onFailure
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: Self.contentTypes,
                                                    asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = self
        host.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController,
                        didPickDocumentsAt urls: [URL]) {
        let handler = onPick
        clearHandlers()
        handler?(urls)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        let handler = onCancel
        clearHandlers()
        handler?()
    }

    private func clearHandlers() {
        onPick = nil
        onCancel = nil
        onFailure = nil
    }

    private static func topViewController() -> UIViewController? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        guard var top = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController else {
            return nil
        }
        while let presented = top.presentedViewController {
            top = presented
        }
        return top
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct TipsSheet: View {
    @Environment(\.dismiss) private var dismiss

    private let tips: [TipItem] = [
        TipItem(id: 1, icon: "square.and.arrow.down", title: "Bring in audio",
                text: "Import from the session menu, drag files from Files onto a lane, or record with the red button. Each import becomes non-destructive clips."),
        TipItem(id: 2, icon: "cursorarrow", title: "Select and crop",
                text: "In Select, drag across a clip to select a time range. The white handles at each clip edge trim it directly. Tap Crop to keep only the selection."),
        TipItem(id: 3, icon: "arrow.up.and.down.and.arrow.left.and.right", title: "Move clips anywhere",
                text: "In Move, drag a clip along its lane or up and down to another track. You can also touch and hold the white grip for system drag and drop."),
        TipItem(id: 4, icon: "scissors", title: "Split, cut, delete",
                text: "Split cuts clips at the playhead. Delete removes the selection and closes the gap in each affected track. Cut and Paste sit beside it."),
        TipItem(id: 5, icon: "wand.and.stars", title: "Shape the sound",
                text: "Select a clip, then apply Amplify, Normalize, Fade In, Fade Out or Reverse. When a time selection exists, the effect changes only that range."),
        TipItem(id: 6, icon: "square.and.arrow.up", title: "Undo, autosave, export",
                text: "Undo keeps 60 steps. Your session autosaves as you edit. Export WAV from the menu, then share it or save it to Files.")
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("A pocket multitrack editor: drag, trim, crop, and play.")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(WCTheme.textSecondary)
                        .padding(.horizontal, 2)

                    ForEach(tips) { tip in
                        TipRow(tip: tip)
                    }
                }
                .padding(16)
            }
            .background(WCTheme.background.ignoresSafeArea())
            .navigationTitle("Editing Tips")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(WCTheme.accent)
                }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

private struct TipItem: Identifiable {
    let id: Int
    let icon: String
    let title: String
    let text: String
}

private struct TipRow: View {
    let tip: TipItem

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: tip.icon)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(WCTheme.accent)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 10).fill(WCTheme.accent.opacity(0.12)))

            VStack(alignment: .leading, spacing: 3) {
                Text(tip.title)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(WCTheme.textPrimary)
                Text(tip.text)
                    .font(.system(size: 12.5, weight: .regular))
                    .foregroundStyle(WCTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(WCTheme.panel))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(WCTheme.strokeSoft, lineWidth: 1))
    }
}
