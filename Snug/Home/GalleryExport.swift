import Foundation

/// Result of exporting one or more scans from the gallery.
struct GalleryExportOutcome: Sendable {
    struct Failure: Sendable, Hashable {
        let title: String
        let reason: String
    }

    var urls: [URL] = []
    var failures: [Failure] = []

    /// One line per failed scan, for the alert.
    var failureMessage: String {
        failures.map { "\($0.title): \($0.reason)" }.joined(separator: "\n")
    }
}

/// Runs the same export as ExportView for each scan, in order.
/// Per scan: STL + model.usdz when it has a model; images zip when it has images
/// (the Mac command-line tool reads that zip).
enum GalleryExport {
    @MainActor
    static func run(_ scans: [Scan], progress: (_ index: Int, _ total: Int) -> Void) async -> GalleryExportOutcome {
        var outcome = GalleryExportOutcome()
        for (i, scan) in scans.enumerated() {
            progress(i + 1, scans.count)
            if !scan.hasModel && scan.imageCount == 0 {
                outcome.failures.append(.init(title: scan.title, reason: "No model and no images."))
                continue
            }
            if scan.hasModel {
                do {
                    let mpu = try await MeshExporter.metersPerUnit(of: scan.modelURL)
                    let mesh = try await Task.detached {
                        try MeshExporter.exportMesh(
                            source: scan.modelURL, name: scan.name, directory: scan.exportFolder,
                            metersPerUnit: mpu)
                    }.value
                    outcome.urls += [mesh.url, scan.modelURL]
                } catch {
                    outcome.failures.append(.init(title: scan.title, reason: error.localizedDescription))
                }
            }
            if scan.imageCount > 0 {
                do {
                    let zip = try await Task.detached {
                        try MeshExporter.zipFolder(scan.imagesFolder, name: scan.name, directory: scan.exportFolder)
                    }.value
                    outcome.urls.append(zip)
                } catch {
                    outcome.failures.append(.init(title: scan.title, reason: error.localizedDescription))
                }
            }
        }
        return outcome
    }
}
