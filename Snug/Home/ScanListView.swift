import SwiftUI

/// Home screen: the Projects gallery. One horizontally scrolling row of scan cards
/// per project, Unfiled last; multi-select management; new scan; About.
struct ScanListView: View {
    @Environment(ScanStore.self) private var store

    @State private var path: [Scan] = []
    @State private var query = ""

    // New scan
    @State private var showModePicker = false
    @State private var captureScan: Scan?
    @State private var createError: String?
    @State private var reconstructScan: Scan?
    /// A scan with a model, awaiting confirmation to rebuild it.
    @State private var rebuildTarget: Scan?

    // Selection
    @State private var isSelecting = false
    @State private var selection: Set<Scan.ID> = []

    // Actions
    @State private var renameTarget: Scan?
    @State private var renameText = ""
    @State private var moveTarget: ScanIDs?
    @State private var tagTarget: ScanIDs?
    @State private var deleteTarget: ScanIDs?
    @State private var actionError: String?

    // Export
    @State private var exportProgress: (index: Int, total: Int)?
    @State private var shareItems: ShareItems?
    @State private var pendingExportFailures: String?
    @State private var exportFailures: String?

    private var visibleScans: [Scan] { GalleryLogic.filter(store.scans, query: query) }
    private var selectedScans: [Scan] { visibleScans.filter { selection.contains($0.id) } }

    var body: some View {
        NavigationStack(path: $path) {
            content
                .background(Theme.Colors.background.ignoresSafeArea())
                .navigationTitle(isSelecting ? GalleryLogic.selectionTitle(count: selectedScans.count) : "Projects")
                .navigationDestination(for: Scan.self) { scan in
                    ScanViewerScreen(scan: scan)
                }
                .searchable(text: $query)
                .toolbar { toolbarContent }
                .overlay(alignment: .bottom) {
                    if !isSelecting { newScanButton }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if isSelecting { actionBar }
                }
        }
        .overlay {
            if let exportProgress { ExportProgressOverlay(index: exportProgress.index, total: exportProgress.total) }
        }
        .sheet(isPresented: $showModePicker) {
            ModePickerView { mode in
                showModePicker = false
                start(mode)
            }
            .presentationDetents([.medium])
        }
        .sheet(item: $moveTarget) { MoveToProjectSheet(target: $0) }
        .sheet(item: $tagTarget) { TagSheet(target: $0) }
        .sheet(item: $shareItems, onDismiss: {
            exportFailures = pendingExportFailures
            pendingExportFailures = nil
        }) { ShareSheet(urls: $0.urls) }
        .fullScreenCover(item: $captureScan, onDismiss: { store.reload() }) { scan in
            CaptureFlowView(scan: scan) { captureScan = nil }
        }
        .fullScreenCover(item: $reconstructScan, onDismiss: { store.reload() }) { scan in
            ReconstructionView(scan: scan) { reconstructScan = nil }
        }
        .confirmationDialog(rebuildTarget.map(ScanRowInfo.rebuildTitle) ?? "",
                            isPresented: Binding(get: { rebuildTarget != nil }, set: { if !$0 { rebuildTarget = nil } }),
                            titleVisibility: .visible, presenting: rebuildTarget) { scan in
            Button("Reconstruct again", role: .destructive) { reconstructScan = scan }
            Button("Cancel", role: .cancel) {}
        } message: { scan in
            Text(ScanRowInfo.rebuildMessage(measurementCount: ScanRebuild.measurementCount(scan)))
        }
        .confirmationDialog(deleteTarget.map { GalleryLogic.deleteTitle(count: $0.ids.count) } ?? "",
                            isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }),
                            titleVisibility: .visible, presenting: deleteTarget) { target in
            Button("Delete", role: .destructive) { delete(target) }
        } message: { _ in
            Text(GalleryLogic.deleteMessage)
        }
        .alert("Rename scan", isPresented: Binding(get: { renameTarget != nil }, set: { if !$0 { renameTarget = nil } })) {
            TextField("Name", text: $renameText)
            Button("Save") { saveRename() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Leave empty to show the date.")
        }
        .alert("Scan not created", isPresented: Binding(get: { createError != nil }, set: { if !$0 { createError = nil } })) {
            Button("OK") {}
        } message: { Text(createError ?? "") }
        .alert("Action failed", isPresented: Binding(get: { actionError != nil }, set: { if !$0 { actionError = nil } })) {
            Button("OK") {}
        } message: { Text(actionError ?? "") }
        .alert("Export incomplete", isPresented: Binding(get: { exportFailures != nil }, set: { if !$0 { exportFailures = nil } })) {
            Button("OK") {}
        } message: { Text(exportFailures ?? "") }
        .onAppear { store.reload() }
        .onChange(of: store.scans) { _, scans in
            let ids = Set(scans.map(\.id))
            selection = selection.intersection(ids)
        }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if store.scans.isEmpty {
            ContentUnavailableView("No scans", systemImage: "cube.transparent",
                                   description: Text("Tap New Scan to capture an object or an area."))
        } else if visibleScans.isEmpty {
            ContentUnavailableView.search(text: query)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(GalleryLogic.sections(visibleScans)) { section in
                        sectionView(section)
                    }
                }
            }
            .contentMargins(.bottom, 100, for: .scrollContent)
        }
    }

    private func sectionView(_ section: GallerySection) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(section.title).font(Theme.Fonts.sectionTitle).foregroundStyle(Theme.Colors.textPrimary).lineLimit(1)
                Text(section.countText).font(Theme.Fonts.caption).foregroundStyle(Theme.Colors.textSecondary)
                Spacer()
                if isSelecting {
                    let allSelected = Set(section.scans.map(\.id)).isSubset(of: selection)
                    Button(allSelected ? "Deselect all" : "Select all") {
                        selection = GalleryLogic.toggledSelection(selection, section: section.scans.map(\.id))
                    }
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.accentText)
                }
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 44)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                      spacing: 12) {
                ForEach(section.scans) { scan in card(scan) }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    @ViewBuilder
    private func card(_ scan: Scan) -> some View {
        if isSelecting {
            Button { toggleSelection(scan) } label: {
                ScanCardView(scan: scan, isSelecting: true, isSelected: selection.contains(scan.id))
            }
            .buttonStyle(.plain)
        } else {
            Button { path.append(scan) } label: { ScanCardView(scan: scan) }
                .buttonStyle(.plain)
                .contextMenu { contextMenu(for: scan) }
        }
    }

    @ViewBuilder
    private func contextMenu(for scan: Scan) -> some View {
        let actions = ScanRowInfo.actions(hasModel: scan.hasModel, imageCount: scan.imageCount)
        Button("Rename", systemImage: "pencil") {
            renameText = scan.metadata.name ?? ""
            renameTarget = scan
        }
        Button("Move to project", systemImage: "folder") { moveTarget = ScanIDs(ids: [scan.id]) }
        Button("Tags", systemImage: "tag") { tagTarget = ScanIDs(ids: [scan.id]) }
        if actions.contains(.reconstruct) {
            Button("Reconstruct", systemImage: "wand.and.stars") { reconstructScan = scan }
        }
        if actions.contains(.reconstructAgain) {
            Button("Reconstruct again", systemImage: "wand.and.stars") { rebuildTarget = scan }
        }
        if actions.contains(.export) {
            Button("Export", systemImage: "square.and.arrow.up") { export([scan]) }
        }
        if actions.contains(.delete) {
            Button("Delete", systemImage: "trash", role: .destructive) { deleteTarget = ScanIDs(ids: [scan.id]) }
        }
    }

    // MARK: Chrome

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if !isSelecting {
            ToolbarItem(placement: .topBarLeading) {
                HStack(spacing: 10) {
                    NavigationLink { AboutView() } label: { Image(systemName: "info.circle") }
                        .accessibilityLabel("About")
                    EnvironmentBadge(environment: BuildInfo().environment)
                }
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            if isSelecting {
                Button("Done") { isSelecting = false; selection = [] }
                    .fontWeight(.semibold)
            } else if !store.scans.isEmpty {
                Button("Select") { isSelecting = true }
            }
        }
    }

    private var newScanButton: some View {
        Button { showModePicker = true } label: {
            Image(systemName: "plus")
                .font(.system(size: 28, weight: .semibold))
                .foregroundStyle(Theme.Colors.onAccent)
                .frame(width: 64, height: 64)
                .background(Theme.Colors.accent, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .shadow(color: Theme.Colors.accent.opacity(0.35), radius: 10, y: 5)
        }
        .accessibilityLabel("New Scan")
        .padding(.bottom, 24)
    }

    private var actionBar: some View {
        let none = selectedScans.isEmpty
        return HStack {
            barButton("Move", "folder", disabled: none) { moveTarget = ScanIDs(ids: selectedScans.map(\.id)) }
            barButton("Export", "square.and.arrow.up", disabled: none) { export(selectedScans) }
            barButton("Tag", "tag", disabled: none) { tagTarget = ScanIDs(ids: selectedScans.map(\.id)) }
            barButton("Delete", "trash", disabled: none, destructive: true) {
                deleteTarget = ScanIDs(ids: selectedScans.map(\.id))
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 6)
        .frame(maxWidth: .infinity)
        .background(Theme.Colors.surface.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Theme.Colors.separator.frame(height: 1) }
    }

    private func barButton(_ title: String, _ symbol: String, disabled: Bool, destructive: Bool = false,
                           action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 20))
                Text(title).font(.system(size: 11, weight: .medium, design: .rounded))
            }
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .foregroundStyle(destructive ? Theme.Colors.poor : Theme.Colors.accent)
        .disabled(disabled)
        .accessibilityLabel(title == "Move" ? "Move to project" : title)
    }

    // MARK: Actions

    private func toggleSelection(_ scan: Scan) {
        if selection.contains(scan.id) { selection.remove(scan.id) } else { selection.insert(scan.id) }
    }

    private func start(_ mode: ScanMode) {
        do {
            captureScan = try store.createScan(mode: mode)
        } catch {
            createError = error.localizedDescription
        }
    }

    private func saveRename() {
        guard let scan = renameTarget else { return }
        let name = GalleryLogic.normalized(renameText)
        do {
            try store.update(scan) { $0.name = name }
        } catch {
            actionError = "The name was not saved. \(error.localizedDescription)"
        }
        renameTarget = nil
    }

    private func delete(_ target: ScanIDs) {
        let scans = store.scans.filter { target.ids.contains($0.id) }
        do {
            try store.delete(scans)
        } catch {
            actionError = "Some scans were not deleted. \(error.localizedDescription)"
        }
        selection = selection.subtracting(target.ids)
        if isSelecting && selection.isEmpty && store.scans.isEmpty { isSelecting = false }
    }

    private func export(_ scans: [Scan]) {
        guard !scans.isEmpty, exportProgress == nil else { return }
        exportProgress = (1, scans.count)
        Task {
            let outcome = await GalleryExport.run(scans) { exportProgress = ($0, $1) }
            exportProgress = nil
            if outcome.urls.isEmpty {
                exportFailures = outcome.failureMessage
            } else {
                pendingExportFailures = outcome.failures.isEmpty ? nil : outcome.failureMessage
                shareItems = ShareItems(urls: outcome.urls)
            }
        }
    }
}

private struct ModePickerView: View {
    let onPick: (ScanMode) -> Void

    var body: some View {
        NavigationStack {
            List(ScanMode.allCases, id: \.self) { mode in
                Button { onPick(mode) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ScanRowInfo.modeText(mode)).font(Theme.Fonts.cardTitle).foregroundStyle(Theme.Colors.textPrimary)
                        Text(ScanRowInfo.modeDescription(mode)).font(Theme.Fonts.body).foregroundStyle(Theme.Colors.textSecondary)
                    }
                }
                .listRowBackground(Theme.Colors.surface)
            }
            .themeBackground()
            .navigationTitle("Scan mode")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
