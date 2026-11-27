import SwiftUI

/// STL (mm) + USDZ + Images zip, via share sheet. Owner: export agent.
struct ExportView: View {
    let scan: Scan
    /// True when shown as a tab body: no navigation title of its own.
    var embedded = false

    @State private var isExporting = false
    @State private var mesh: MeshExportResult?
    @State private var zipURL: URL?
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                Button {
                    Task { await export() }
                } label: {
                    Text(isExporting ? "Exporting" : "Export")
                }
                .buttonStyle(.themePrimary)
                .disabled(isExporting || !(scan.hasModel || scan.imageCount > 0))
                .exportRow()
                if isExporting {
                    HStack {
                        ProgressView().tint(Theme.Colors.textSecondary)
                        Text("Exporting. Zipping images can take a while.")
                    }
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .exportRow()
                }
                if let errorMessage {
                    Text(errorMessage).font(Theme.Fonts.body).foregroundStyle(Theme.Colors.poor)
                        .exportRow()
                }
            }

            if let mesh {
                Section("Mesh") {
                    ShareLink(item: mesh.url) {
                        Label(mesh.url.lastPathComponent, systemImage: "square.and.arrow.up")
                    }
                    .exportLink()
                    Text(sizeText(mesh.sizeMM)).font(Theme.Fonts.numeralSmall)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .exportRow()
                    if !mesh.isSTL {
                        Text("STL export unavailable on this device; exported OBJ (millimetres).")
                            .font(Theme.Fonts.caption).foregroundStyle(Theme.Colors.textSecondary)
                            .exportRow()
                    }
                }
            }
            if mesh != nil {
                Section("Original model (metres)") {
                    ShareLink(item: scan.modelURL) {
                        Label("model.usdz", systemImage: "square.and.arrow.up")
                    }
                    .exportLink()
                }
            }
            if let zipURL {
                Section("Images") {
                    ShareLink(item: zipURL) {
                        Label(zipURL.lastPathComponent, systemImage: "square.and.arrow.up")
                    }
                    .exportLink()
                }
            }
            if mesh != nil || zipURL != nil {
                Section {
                    ShareLink(items: allItems) {
                        Label("Share all", systemImage: "square.and.arrow.up.on.square")
                    }
                    .exportLink()
                }
            }
        }
        .modifier(PanelOrScreenBackground(embedded: embedded))
        .modifier(StandaloneTitle(enabled: !embedded))
    }

    private var allItems: [URL] {
        var items: [URL] = []
        if let mesh { items += [mesh.url, scan.modelURL] }
        if let zipURL { items.append(zipURL) }
        return items
    }

    private func sizeText(_ s: SIMD3<Double>) -> String {
        String(format: "Bounding box: %.1f x %.1f x %.1f mm", s.x, s.y, s.z)
    }

    private func export() async {
        isExporting = true
        errorMessage = nil
        mesh = nil
        zipURL = nil
        let scan = scan
        var failures: [String] = []

        if scan.hasModel {
            do {
                let mpu = try await MeshExporter.metersPerUnit(of: scan.modelURL)
                mesh = try await Task.detached {
                    try MeshExporter.exportMesh(
                        source: scan.modelURL, name: scan.name, directory: scan.exportFolder,
                        metersPerUnit: mpu)
                }.value
            } catch {
                failures.append(error.localizedDescription)
            }
        } else {
            failures.append("No model.usdz in this scan; mesh not exported.")
        }

        if scan.imageCount > 0 {
            do {
                zipURL = try await Task.detached {
                    try MeshExporter.zipFolder(
                        scan.imagesFolder, name: scan.name, directory: scan.exportFolder)
                }.value
            } catch {
                failures.append(error.localizedDescription)
            }
        } else {
            failures.append("No images in this scan; zip not created.")
        }

        errorMessage = failures.isEmpty ? nil : failures.joined(separator: "\n")
        isExporting = false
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

    func exportLink() -> some View {
        font(Theme.Fonts.body).foregroundStyle(Theme.Colors.accentText).exportRow()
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
