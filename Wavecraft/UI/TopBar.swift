import SwiftUI

struct TopBar: View {
    @Bindable var store: EditorStore
    var compact: Bool = false
    let onImport: () -> Void
    let onNew: () -> Void
    let onExport: () -> Void
    let onTips: () -> Void

    var body: some View {
        HStack(spacing: 9) {
            BrandMark()

            VStack(alignment: .leading, spacing: 1) {
                Text("WAVECRAFT")
                    .font(.system(size: 8.5, weight: .heavy, design: .rounded))
                    .tracking(1.6)
                    .foregroundStyle(WCTheme.accent)
                Text(store.project.title)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(WCTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            .layoutPriority(1)

            Spacer(minLength: 4)

            SaveBadge(isSaving: store.isSaving)

            Menu {
                Button {
                    onImport()
                } label: {
                    Label("Import Audio…", systemImage: "square.and.arrow.down")
                }
                .disabled(!store.canEdit)

                Button {
                    store.addTrack()
                } label: {
                    Label("Add Track", systemImage: "plus")
                }
                .disabled(!store.canEdit)

                Button {
                    onExport()
                } label: {
                    Label("Export WAV…", systemImage: "square.and.arrow.up")
                }
                .disabled(store.project.isEmpty || store.isExporting || !store.canEdit)

                Divider()

                Button {
                    onTips()
                } label: {
                    Label("Editing Tips", systemImage: "lightbulb")
                }

                Button {
                    store.loadDemo()
                } label: {
                    Label("Load Demo Session", systemImage: "sparkles")
                }
                .disabled(!store.canEdit)

                Divider()

                Button(role: .destructive) {
                    onNew()
                } label: {
                    Label("New Session", systemImage: "plus.square")
                }
                .disabled(!store.canEdit)
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(WCTheme.textPrimary)
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 10).fill(WCTheme.panel))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(WCTheme.stroke, lineWidth: 1))
            }
            .accessibilityLabel("Session menu")
        }
        .padding(.horizontal, compact ? 10 : 14)
        .frame(height: compact ? 38 : 52)
        .background(WCTheme.background)
    }
}

private struct BrandMark: View {
    private let barHeights: [CGFloat] = [9, 17, 12, 6]

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .fill(
                    LinearGradient(colors: [WCTheme.accent, WCTheme.accentDeep],
                                   startPoint: .topLeading,
                                   endPoint: .bottomTrailing)
                )
            HStack(spacing: 2) {
                ForEach(0..<barHeights.count, id: \.self) { index in
                    Capsule()
                        .fill(WCTheme.background.opacity(0.9))
                        .frame(width: 2.4, height: barHeights[index])
                }
            }
        }
        .frame(width: 34, height: 34)
        .shadow(color: WCTheme.accent.opacity(0.25), radius: 6, x: 0, y: 2)
        .accessibilityHidden(true)
    }
}

private struct SaveBadge: View {
    let isSaving: Bool

    var body: some View {
        HStack(spacing: 4) {
            if isSaving {
                ProgressView()
                    .controlSize(.mini)
                    .tint(WCTheme.textSecondary)
                Text("Saving")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(WCTheme.textSecondary)
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(WCTheme.accent.opacity(0.9))
                Text("Saved")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(WCTheme.textSecondary)
            }
        }
        .padding(.horizontal, 7)
        .frame(height: 24)
        .background(Capsule().fill(WCTheme.panel.opacity(0.8)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(isSaving ? "Saving session" : "Session saved")
    }
}
