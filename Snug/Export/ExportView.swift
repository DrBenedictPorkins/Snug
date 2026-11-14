import SwiftUI

/// STL (mm) + USDZ + Images zip, via share sheet. Owner: export agent.
struct ExportView: View {
    let scan: Scan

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
                .disabled(isExporting || !(scan.hasModel || scan.imageCount > 0))
                if isExporting {
                    HStack { ProgressView(); Text("Exporting. Zipping images can take a while.") }
                        .foregroundStyle(.secondary)
                }
                if let errorMessage {
                    Text(errorMessage).foregroundStyle(.red)
                }
            }

            if let mesh {
                Section("Mesh") {
                    ShareLink(item: mesh.url) {
                        Label(mesh.url.lastPathComponent, systemImage: "square.and.arrow.up")
                    }
                    Text(sizeText(mesh.sizeMM)).font(.footnote.monospacedDigit())
                    if !mesh.isSTL {
                        Text("STL export unavailable on this device; exported OBJ (millimetres).")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            if mesh != nil {
                Section("Original model (metres)") {
                    ShareLink(item: scan.modelURL) {
                        Label("model.usdz", systemImage: "square.and.arrow.up")
                    }
                }
            }
            if let zipURL {
                Section("Images") {
                    ShareLink(item: zipURL) {
                        Label(zipURL.lastPathComponent, systemImage: "square.and.arrow.up")
                    }
                }
            }
            if mesh != nil || zipURL != nil {
                Section {
                    ShareLink(items: allItems) {
                        Label("Share all", systemImage: "square.and.arrow.up.on.square")
                    }
                }
            }
        }
        .navigationTitle("Export")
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
