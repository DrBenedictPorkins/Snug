import SwiftUI

/// Home screen: past scans, new scan, About.
struct ScanListView: View {
    @Environment(ScanStore.self) private var store
    @State private var showModePicker = false
    @State private var captureScan: Scan?
    @State private var createError: String?
    @State private var path: [Scan] = []

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if store.scans.isEmpty {
                    ContentUnavailableView("No scans", systemImage: "cube.transparent",
                                           description: Text("Tap New Scan to capture an object or an area."))
                } else {
                    List(store.scans) { scan in
                        NavigationLink(value: scan) { ScanRow(scan: scan) }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button("Delete", role: .destructive) { pendingDelete = scan }
                            }
                            .contextMenu { ScanActionsMenu(scan: scan, pendingDelete: $pendingDelete, path: $path,
                                                           reconstruct: { reconstructScan = scan }) }
                    }
                }
            }
            .navigationTitle("Snug")
            .navigationDestination(for: Scan.self) { scan in
                ScanDetailView(scan: scan)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    HStack(spacing: 10) {
                        NavigationLink { AboutView() } label: { Image(systemName: "info.circle") }
                            .accessibilityLabel("About")
                        EnvironmentBadge(environment: BuildInfo().environment)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("New Scan", systemImage: "plus") { showModePicker = true }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button { showModePicker = true } label: {
                    Label("New Scan", systemImage: "camera.viewfinder").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding()
            }
        }
        .sheet(isPresented: $showModePicker) {
            ModePickerView { mode in
                showModePicker = false
                start(mode)
            }
            .presentationDetents([.medium])
        }
        .fullScreenCover(item: $captureScan, onDismiss: { store.reload() }) { scan in
            CaptureFlowView(scan: scan) { captureScan = nil }
        }
        .fullScreenCover(item: $reconstructScan, onDismiss: { store.reload() }) { scan in
            ReconstructionView(scan: scan) { reconstructScan = nil }
        }
        .confirmationDialog(pendingDelete.map(ScanRowInfo.deleteTitle) ?? "Delete scan?",
                            isPresented: Binding(get: { pendingDelete != nil },
                                                 set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible, presenting: pendingDelete) { scan in
            Button("Delete", role: .destructive) { try? store.delete(scan) }
        } message: { _ in
            Text("The images, model and measurements are removed from this iPhone.")
        }
        .alert("Scan not created", isPresented: Binding(get: { createError != nil },
                                                         set: { if !$0 { createError = nil } })) {
            Button("OK") {}
        } message: { Text(createError ?? "") }
        .onAppear { store.reload() }
    }

    @State private var pendingDelete: Scan?
    @State private var reconstructScan: Scan?

    private func start(_ mode: ScanMode) {
        do {
            captureScan = try store.createScan(mode: mode)
        } catch {
            createError = error.localizedDescription
        }
    }
}

private struct ScanRow: View {
    let scan: Scan

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(ScanRowInfo.dateText(scan.date)).font(.headline)
            Text(ScanRowInfo.summary(mode: scan.mode, imageCount: scan.imageCount, hasModel: scan.hasModel))
                .font(.subheadline).foregroundStyle(.secondary)
        }
    }
}

/// Context-menu actions for a row. Delete and reconstruct are handled by the parent.
private struct ScanActionsMenu: View {
    let scan: Scan
    @Binding var pendingDelete: Scan?
    @Binding var path: [Scan]
    let reconstruct: () -> Void

    var body: some View {
        // Viewer and export are reached through the detail screen.
        Button("Details", systemImage: "list.bullet") { path.append(scan) }
        if ScanRowInfo.actions(hasModel: scan.hasModel, imageCount: scan.imageCount).contains(.reconstruct) {
            Button("Reconstruct", systemImage: "wand.and.stars", action: reconstruct)
        }
        Button("Delete", systemImage: "trash", role: .destructive) { pendingDelete = scan }
    }
}

private struct ModePickerView: View {
    let onPick: (ScanMode) -> Void

    var body: some View {
        NavigationStack {
            List(ScanMode.allCases, id: \.self) { mode in
                Button { onPick(mode) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ScanRowInfo.modeText(mode)).font(.headline)
                        Text(ScanRowInfo.modeDescription(mode)).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .foregroundStyle(.primary)
            }
            .navigationTitle("Scan mode")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

/// Detail push: every action for one scan.
struct ScanDetailView: View {
    private let pushed: Scan
    @Environment(ScanStore.self) private var store

    init(scan: Scan) { pushed = scan }

    /// The store's current value for this scan; it changes after reconstruction.
    private var scan: Scan { store.scans.first { $0.id == pushed.id } ?? pushed }
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false
    @State private var reconstructing = false
    @State private var refresh = 0

    var body: some View {
        let actions = ScanRowInfo.actions(hasModel: scan.hasModel, imageCount: scan.imageCount)
        List {
            Section {
                LabeledContent("Date", value: ScanRowInfo.dateText(scan.date))
                LabeledContent("Mode", value: ScanRowInfo.modeText(scan.mode))
                LabeledContent("Images", value: "\(scan.imageCount)")
                LabeledContent("Model", value: ScanRowInfo.modelStatus(hasModel: scan.hasModel))
            }
            Section {
                if actions.contains(.viewMeasure) {
                    NavigationLink { ModelViewerView(scan: scan) } label: {
                        Label("View / Measure", systemImage: "ruler")
                    }
                }
                if actions.contains(.reconstruct) {
                    Button { reconstructing = true } label: {
                        Label("Reconstruct", systemImage: "wand.and.stars")
                    }
                }
                NavigationLink { ExportView(scan: scan) } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                }
                Button(role: .destructive) { confirmDelete = true } label: {
                    Label("Delete", systemImage: "trash")
                }
            }
        }
        .id(refresh)
        .navigationTitle(ScanRowInfo.dateText(scan.date))
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(isPresented: $reconstructing, onDismiss: { store.reload(); refresh += 1 }) {
            ReconstructionView(scan: scan) { reconstructing = false }
        }
        .confirmationDialog(ScanRowInfo.deleteTitle(scan), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                try? store.delete(scan)
                dismiss()
            }
        } message: {
            Text("The images, model and measurements are removed from this iPhone.")
        }
    }
}
