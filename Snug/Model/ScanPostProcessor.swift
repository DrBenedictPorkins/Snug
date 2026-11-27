import Foundation
import os

/// Computes what is missing for a scan folder (metrics, thumbnail, quality) and
/// writes it to scan.json / thumbnail.png. Failures are logged, never shown:
/// this is work the person did not ask for.
enum ScanPostProcessor {
    static let log = Logger(subsystem: "com.byteclub.snug", category: "PostProcess")

    /// Folders whose model thumbnail failed to render in this launch. A failed render
    /// leaves the recorded style stale; without this the scan would be retried on every pass.
    private static let failedThumbnails = OSAllocatedUnfairLock(initialState: Set<String>())

    /// What `process` would do for a folder right now.
    struct Pending: Equatable, Sendable {
        var metrics = false
        var thumbnail = false
        var quality = false
        var isEmpty: Bool { !metrics && !thumbnail && !quality }
    }

    /// Reads the folder: model present and metrics missing; thumbnail missing or
    /// older than the model; quality missing and computable from the stored stats.
    static func pending(folder: URL) -> Pending {
        let fm = FileManager.default
        let model = folder.appending(path: "model.usdz")
        let thumb = folder.appending(path: "thumbnail.png")
        let images = folder.appending(path: "Images", directoryHint: .isDirectory)
        let meta = ScanMetadataFile.load(folder: folder)
        let hasModel = fm.fileExists(atPath: model.path)
        var p = Pending()
        p.metrics = hasModel && meta.metrics == nil
        if let thumbDate = modificationDate(thumb) {
            if hasModel, let modelDate = modificationDate(model), modelDate > thumbDate { p.thumbnail = true }
            // Model thumbnails rendered in an older style are re-rendered, once per launch.
            if hasModel, meta.thumbnailStyle != ScanThumbnail.styleVersion,
               !failedThumbnails.withLock({ $0.contains(folder.path) }) {
                p.thumbnail = true
            }
        } else {
            p.thumbnail = hasModel || ScanThumbnail.firstImage(in: images) != nil
        }
        // Stats that yield no verdict (no shots) leave nothing to do.
        p.quality = meta.quality == nil && QualityRule.evaluate(meta.reconstruction) != nil
        return p
    }

    /// Fills in whatever `pending(folder:)` reports for this scan.
    static func process(scan: Scan) async {
        await run(folder: scan.folder, reconstruction: nil, priority: .utility)
    }

    /// After a reconstruction: the stats replace the previous ones and metrics,
    /// quality and thumbnail are recomputed even if present.
    static func processReconstruction(scan: Scan, stats: ReconstructionStats) async {
        await run(folder: scan.folder, reconstruction: stats, priority: .userInitiated)
    }

    /// One scan at a time, low priority. Scans with nothing pending are skipped.
    static func backfill(_ scans: [Scan]) async {
        for scan in scans {
            if Task.isCancelled { return }
            let folder = scan.folder
            let todo = await Task.detached(priority: .background) { pending(folder: folder) }.value
            guard !todo.isEmpty else { continue }
            await run(folder: folder, reconstruction: nil, priority: .background)
        }
    }

    // MARK: -

    private static func run(folder: URL, reconstruction: ReconstructionStats?, priority: TaskPriority) async {
        let force = reconstruction != nil
        let todo = await Task.detached(priority: priority) { pending(folder: folder) }.value
        let model = folder.appending(path: "model.usdz")
        let hasModel = FileManager.default.fileExists(atPath: model.path)

        // Metrics. metersPerUnit comes from RealityKit (main actor), the rest runs detached.
        var metrics: MeshMetrics?
        var metricsDone = false
        if hasModel && (force || todo.metrics) {
            do {
                let mpu = Double(try await MeshExporter.metersPerUnit(of: model))
                metrics = try await Task.detached(priority: priority) {
                    let mesh = try MeshLoader.load(url: model, metersPerUnit: mpu)
                    return MeshGeometry.metrics(metres: mesh)
                }.value
            } catch {
                log.error("Metrics failed for \(folder.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
            metricsDone = true
        }

        // Thumbnail.
        var thumbnailWritten = false
        if force || todo.thumbnail {
            let thumb = folder.appending(path: "thumbnail.png")
            let images = folder.appending(path: "Images", directoryHint: .isDirectory)
            do {
                try await Task.detached(priority: priority) {
                    let image = hasModel
                        ? try ScanThumbnail.renderModel(url: model)
                        : try ScanThumbnail.renderFirstImage(in: images)
                    try ScanThumbnail.writePNG(image, to: thumb)
                }.value
                thumbnailWritten = true
            } catch {
                _ = failedThumbnails.withLock { $0.insert(folder.path) }
                log.error("Thumbnail failed for \(folder.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
                // A re-run must not leave the previous model's thumbnail in place.
                if force { try? FileManager.default.removeItem(at: thumb) }
            }
        }

        // Write on the main actor, where ScanStore.update also writes, so a rename
        // made while this ran is not lost in the read-modify-write.
        let writeMetrics = metricsDone && (force || metrics != nil)
        let writeQuality = force || todo.quality
        // Only model thumbnails carry a style; first-image thumbnails are not re-rendered for style.
        let writeStyle = thumbnailWritten && hasModel
        guard writeMetrics || writeQuality || writeStyle else { return }
        do {
            try await MainActor.run {
                try ScanMetadataFile.update(folder: folder) { m in
                    if writeMetrics { m.metrics = metrics }
                    if writeStyle { m.thumbnailStyle = ScanThumbnail.styleVersion }
                    if let reconstruction { m.reconstruction = reconstruction }
                    if writeQuality { m.quality = QualityRule.evaluate(m.reconstruction) }
                }
            }
        } catch {
            log.error("scan.json write failed for \(folder.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    private static func modificationDate(_ url: URL) -> Date? {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
    }
}
