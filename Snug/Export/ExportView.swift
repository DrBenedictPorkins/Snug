import SwiftUI

/// Rows for STL (mm), USDZ and the images zip. Tapping a row prepares it if needed, then opens the share sheet.
/// Logic lives in ExportLogic.
struct ExportView: View {
    let scan: Scan
    /// True when shown as a tab body: no navigation title of its own.
    var embedded = false

    @State private var state = ExportState()
    @State private var shareItems: ShareItems?

    private var rows: [ExportRowModel] {
        ExportLogic.rows(hasModel: scan.hasModel, imageCount: scan.imageCount, state: state)
    }

    var body: some View {
        let rows = rows
        List {
            if rows.isEmpty {
                Text(ExportLogic.nothingToExport)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .exportRow()
            } else {
                Section {
                    ForEach(rows) { row in
                        ExportRowView(row: row) { Task { await tap(row.kind) } }
                            .exportRow()
                    }
                }
                if rows.count > 1 {
                    Section {
                        Button {
                            Task { await shareAll() }
                        } label: {
                            Text("Share all").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.themeSecondary)
                        .disabled(!state.preparing.isEmpty)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                    }
                }
            }
        }
        .modifier(PanelOrScreenBackground(embedded: embedded))
        .modifier(StandaloneTitle(enabled: !embedded))
        .task(id: scan) { await refreshFromDisk() }
        .sheet(item: $shareItems) { ShareSheet(urls: $0.urls) }
    }

    // MARK: Actions

    private func tap(_ kind: ExportKind) async {
        switch kind {
        case .usdz:
            shareItems = ShareItems(urls: [scan.modelURL])
        case .mesh:
            if let url = await prepareMesh() { shareItems = ShareItems(urls: [url]) }
        case .images:
            if let url = await prepareZip() { shareItems = ShareItems(urls: [url]) }
        }
    }

    private func shareAll() async {
        async let mesh: URL? = scan.hasModel ? prepareMesh() : nil
        async let zip: URL? = scan.imageCount > 0 ? prepareZip() : nil
        _ = await (mesh, zip)
        let urls = ExportLogic.availableURLs(modelURL: scan.modelURL, hasModel: scan.hasModel, state: state)
        if !urls.isEmpty { shareItems = ShareItems(urls: urls) }
    }

    /// Detects files that are already current so their rows show sizes and share at once.
    private func refreshFromDisk() async {
        let scan = scan
        let found = await Task.detached { ExportDisk.inspect(scan: scan) }.value
        state.usdzBytes = found.usdzBytes
        if !state.preparing.contains(.mesh) {
            // Keep the in-memory result (it has the bounding box) when it is the same current file.
            if let kept = state.mesh, kept.url == found.mesh?.url {
                state.mesh = PreparedMesh(url: kept.url, isSTL: kept.isSTL, sizeMM: kept.sizeMM,
                                          bytes: found.mesh?.bytes ?? kept.bytes)
            } else {
                state.mesh = found.mesh
            }
        }
        if !state.preparing.contains(.images) { state.zip = found.zip }
    }

    /// Writes the mesh unless a current one exists. Returns its URL, or nil after recording the error.
    private func prepareMesh() async -> URL? {
        if let mesh = state.mesh { return mesh.url }
        guard !state.preparing.contains(.mesh) else { return nil }
        state.preparing.insert(.mesh)
        state.errors[.mesh] = nil
        defer { state.preparing.remove(.mesh) }
        let scan = scan
        do {
            let mpu = try await MeshExporter.metersPerUnit(of: scan.modelURL)
            let result = try await Task.detached {
                try MeshExporter.exportMesh(
                    source: scan.modelURL, name: scan.name, directory: scan.exportFolder,
                    metersPerUnit: mpu)
            }.value
            let bytes = ExportDisk.size(of: result.url) ?? 0
            state.mesh = PreparedMesh(url: result.url, isSTL: result.isSTL, sizeMM: result.sizeMM, bytes: bytes)
            return result.url
        } catch {
            state.errors[.mesh] = error.localizedDescription
            return nil
        }
    }

    /// Writes the zip unless a current one exists. Returns its URL, or nil after recording the error.
    private func prepareZip() async -> URL? {
        if let zip = state.zip { return zip.url }
        guard !state.preparing.contains(.images) else { return nil }
        state.preparing.insert(.images)
        state.errors[.images] = nil
        defer { state.preparing.remove(.images) }
        let scan = scan
        do {
            let url = try await Task.detached {
                try MeshExporter.zipFolder(scan.imagesFolder, name: scan.name, directory: scan.exportFolder)
            }.value
            state.zip = PreparedFile(url: url, bytes: ExportDisk.size(of: url) ?? 0)
            return url
        } catch {
            state.errors[.images] = error.localizedDescription
            return nil
        }
    }
}

struct ExportRowView: View {
    let row: ExportRowModel
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: action) {
                HStack(spacing: 14) {
                    Image(systemName: row.symbol)
                        .font(Theme.Fonts.button)
                        .foregroundStyle(Theme.Colors.accentText)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.title)
                            .font(Theme.Fonts.body)
                            .foregroundStyle(Theme.Colors.textPrimary)
                        Text(row.subtitle)
                            .font(Theme.Fonts.caption)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                    Spacer(minLength: 8)
                    if row.isPreparing {
                        ProgressView().tint(Theme.Colors.textSecondary)
                    } else {
                        Image(systemName: "square.and.arrow.up")
                            .font(Theme.Fonts.body)
                            .foregroundStyle(Theme.Colors.accentText)
                    }
                }
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .allowsHitTesting(!row.isPreparing)
            .accessibilityLabel("\(row.title), \(row.subtitle)")

            if let error = row.error {
                Text(error).font(Theme.Fonts.caption).foregroundStyle(Theme.Colors.poor)
                    .padding(.leading, 42)
            }
            if let footnote = row.footnote {
                Text(footnote).font(Theme.Fonts.caption).foregroundStyle(Theme.Colors.textSecondary)
                    .padding(.leading, 42)
            }
        }
    }
}

/// Standalone: the screen background. Embedded: the hosting panel supplies the surface.
private struct PanelOrScreenBackground: ViewModifier {
    let embedded: Bool

    func body(content: Content) -> some View {
        if embedded {
            content.scrollContentBackground(.hidden)
        } else {
            content.themeBackground()
        }
    }
}

private extension View {
    func exportRow() -> some View {
        listRowBackground(Theme.Colors.surface).listRowSeparatorTint(Theme.Colors.separator)
    }
}

/// Sets the navigation title only when the view is a screen of its own. An embedded
/// tab body must not set one: it would replace the title of the screen that hosts it.
private struct StandaloneTitle: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.navigationTitle("Export")
        } else {
            content
        }
    }
}
