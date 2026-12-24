import Combine
import Foundation
import SwiftUI

private enum EditorSheet: Identifiable {
    case tips
    case share(URL)

    var id: String {
        switch self {
        case .tips: return "tips"
        case .share(let url): return "share-\(url.path)"
        }
    }
}

struct EditorScreen: View {
    @Bindable var store: EditorStore
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @State private var showNewProjectDialog = false
    @State private var filePicker = AudioFilePicker()
    @State private var activeSheet: EditorSheet?

    private let ticker = Timer.publish(every: 1.0 / 30.0, on: .main, in: .common).autoconnect()

    private var isCompact: Bool { verticalSizeClass == .compact }

    var body: some View {
        ZStack {
            WCTheme.background
                .ignoresSafeArea()

            VStack(spacing: 0) {
                TopBar(store: store,
                       compact: isCompact,
                       onImport: { pickAudioFiles() },
                       onNew: { showNewProjectDialog = true },
                       onExport: { exportMix() },
                       onTips: { activeSheet = .tips })

                EditorToolbar(store: store, compact: isCompact)

                timelineArea

                bottomControls
            }

            if store.isImporting || store.isExporting {
                BusyOverlay(text: store.isExporting ? "Rendering WAV mix…" : "Adding audio…")
                    .transition(.opacity)
            }

            ToastOverlay(store: store)
        }
        .preferredColorScheme(.dark)
        .animation(.easeInOut(duration: 0.18), value: store.isImporting)
        .animation(.easeInOut(duration: 0.18), value: store.isExporting)
        .onReceive(ticker) { _ in
            store.tick()
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .tips:
                TipsSheet()
            case .share(let url):
                ShareSheet(items: [url])
            }
        }
        .confirmationDialog("Start a new session?",
                            isPresented: $showNewProjectDialog,
                            titleVisibility: .visible) {
            Button("New Session", role: .destructive) {
                store.newProject()
            }
            Button("Load Demo Session") {
                store.loadDemo()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The current session will be replaced. Export it first if you want to keep it.")
        }
        .alert("Wavecraft", isPresented: alertBinding) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.alertMessage ?? "")
        }
        .task(id: store.changeCount) {
            await autosave()
        }
        .task(id: store.toast) {
            await clearToast()
        }
    }

    private func pickAudioFiles() {
        filePicker.present(
            onPick: { urls in
                store.importFiles(urls)
            },
            onCancel: {},
            onFailure: {
                store.alertMessage = "Could not open the file picker."
            }
        )
    }

    @ViewBuilder
    private var bottomControls: some View {
        if isCompact {
            HStack(alignment: .bottom, spacing: 0) {
                ViewportBar(store: store, compact: true)
                    .frame(maxWidth: .infinity)
                TransportBar(store: store, compact: true)
                    .frame(width: 320)
            }
            .frame(height: 52)
            .background(WCTheme.background)
        } else {
            ViewportBar(store: store)
            TransportBar(store: store)
        }
    }

    // MARK: - Timeline

    private var timelineArea: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("PLAYHEAD")
                            .font(.system(size: 7.5, weight: .heavy, design: .rounded))
                            .tracking(0.9)
                            .foregroundStyle(WCTheme.textFaint)
                        Text(Timecode.display(store.playback.playhead))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(WCTheme.amber)
                            .lineLimit(1)
                            .minimumScaleFactor(0.78)
                    }
                    .padding(.leading, TimelineMetrics.horizontalPadding)
                    .frame(width: TimelineMetrics.sidebarWidth + TimelineMetrics.horizontalPadding,
                           height: TimelineMetrics.rulerHeight,
                           alignment: .leading)

                    RulerView(store: store)
                        .frame(height: TimelineMetrics.rulerHeight)
                }
                .padding(.trailing, TimelineMetrics.horizontalPadding)
                .frame(height: TimelineMetrics.rulerHeight)
                .background(WCTheme.background)

                ZStack {
                    ScrollView(.vertical, showsIndicators: false) {
                        LazyVStack(spacing: TimelineMetrics.rowSpacing) {
                            ForEach(store.project.tracks) { track in
                                TrackRowView(store: store, trackID: track.id)
                            }
                            if !store.project.tracks.isEmpty {
                                AddTrackRow(store: store)
                            }
                        }
                        .padding(.top, 4)
                        .padding(.bottom, 14)
                    }

                    if store.project.isEmpty
                        && !store.recorder.isRecording
                        && !store.isPreparingRecording
                        && !store.isImporting {
                        EmptyTimelineView(store: store,
                                          onImport: { pickAudioFiles() },
                                          compact: isCompact)
                            .padding(.top, 4)
                            .transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(WCTheme.background)
            }
            .onAppear {
                store.setLaneWidth(laneWidth(for: width))
            }
            .onChange(of: width) { _, newWidth in
                store.setLaneWidth(laneWidth(for: newWidth))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(WCTheme.background)
    }

    private func laneWidth(for totalWidth: CGFloat) -> Double {
        Double(max(80, totalWidth - TimelineMetrics.horizontalPadding * 2 - TimelineMetrics.sidebarWidth))
    }

    // MARK: - Autosave

    @MainActor
    private func autosave() async {
        let scheduledCount = store.changeCount
        do {
            try await Task.sleep(nanoseconds: 550_000_000)
        } catch {
            return
        }
        guard !Task.isCancelled, store.changeCount == scheduledCount else { return }

        let snapshot = store.project
        store.isSaving = true
        do {
            try await SessionWriter.shared.save(snapshot)
            if store.changeCount == scheduledCount {
                store.isSaving = false
                store.lastSavedAt = Date()
            }
        } catch {
            store.isSaving = false
            store.alertMessage = "Autosave failed: \(error.localizedDescription)"
        }
    }

    @MainActor
    private func clearToast() async {
        guard store.toast != nil else { return }
        do {
            try await Task.sleep(nanoseconds: 2_300_000_000)
        } catch {
            return
        }
        guard !Task.isCancelled else { return }
        store.toast = nil
    }

    // MARK: - Export

    private func exportMix() {
        guard store.canEdit else { return }
        guard !store.project.isEmpty else {
            store.alertMessage = "Add some audio before exporting."
            return
        }
        store.playback.pause()
        store.isExporting = true
        let snapshot = store.project

        Task { @MainActor in
            do {
                let url = try await Task.detached(priority: .userInitiated) {
                    try ExportService.exportMix(snapshot)
                }.value
                store.isExporting = false
                activeSheet = .share(url)
            } catch {
                store.isExporting = false
                store.alertMessage = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    private var alertBinding: Binding<Bool> {
        Binding(
            get: { store.alertMessage != nil },
            set: { isPresented in
                if !isPresented {
                    store.alertMessage = nil
                }
            }
        )
    }
}

private struct AddTrackRow: View {
    @Bindable var store: EditorStore

    var body: some View {
        Button {
            store.addTrack()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .bold))
                Text("Add Track")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
            }
            .foregroundStyle(WCTheme.textSecondary)
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(RoundedRectangle(cornerRadius: 10).fill(WCTheme.panel.opacity(0.45)))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(WCTheme.stroke, style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            )
        }
        .buttonStyle(.plain)
        .disabled(!store.canEdit)
        .padding(.horizontal, TimelineMetrics.horizontalPadding)
        .accessibilityLabel("Add Track")
    }
}
