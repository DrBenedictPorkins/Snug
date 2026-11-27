import XCTest
import CoreGraphics
@testable import Snug

final class MetricsPostProcessorTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "MetricsPostProcessorTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    private func makeScan(model: Bool, image: Bool) async throws -> Scan {
        let folder = root.appending(path: "2026-11-13_100000_object")
        try FileManager.default.createDirectory(at: folder.appending(path: "Images"), withIntermediateDirectories: true)
        if model {
            let src = try MetricsFixtures.triangleCubeUSDA(in: root, metersPerUnit: 0.01, size: 10)
            try MetricsFixtures.writeUSDZ(from: src, to: folder.appending(path: "model.usdz"))
        }
        if image {
            let ctx = CGContext(data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            ctx.setFillColor(red: 0, green: 1, blue: 0, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 30))
            try ScanThumbnail.writePNG(ctx.makeImage()!, to: folder.appending(path: "Images/IMG_0001.png"))
        }
        return try XCTUnwrap(Scan(folder: folder))
    }

    private func mtime(_ url: URL) throws -> Date {
        try XCTUnwrap(url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
    }

    private let stats = ReconstructionStats(shotsTaken: 100, shotsUsed: 70, skippedSamples: 2, invalidSamples: 0,
                                            stitchingIncomplete: false, automaticDownsampling: false,
                                            sparsePoints: 1234, keepSurroundings: false)

    func testBackfillWritesMetricsQualityThumbnailAndIsIdempotent() async throws {
        let scan = try await makeScan(model: true, image: false)
        try ScanMetadataFile.update(folder: scan.folder) { $0.name = "Block"; $0.reconstruction = self.stats }
        XCTAssertEqual(ScanPostProcessor.pending(folder: scan.folder),
                       ScanPostProcessor.Pending(metrics: true, thumbnail: true, quality: true))

        await ScanPostProcessor.process(scan: scan)

        let meta = ScanMetadataFile.load(folder: scan.folder)
        XCTAssertEqual(meta.name, "Block", "existing fields are kept")
        let m = try XCTUnwrap(meta.metrics)
        XCTAssertEqual(m.widthMM, 100, accuracy: 1e-3)
        XCTAssertEqual(m.heightMM, 100, accuracy: 1e-3)
        XCTAssertEqual(m.depthMM, 100, accuracy: 1e-3)
        XCTAssertEqual(m.surfaceCM2, 600, accuracy: 1e-2)
        XCTAssertEqual(try XCTUnwrap(m.volumeCM3), 1000, accuracy: 1e-2)
        XCTAssertEqual(m.triangles, 12)
        XCTAssertEqual(meta.quality, ScanQuality(verdict: .good, reasons: []))
        XCTAssertTrue(FileManager.default.fileExists(atPath: scan.thumbnailURL.path))
        XCTAssertTrue(ScanPostProcessor.pending(folder: scan.folder).isEmpty)

        // Second run: nothing is rewritten.
        let json = try Data(contentsOf: scan.metadataURL)
        let jsonDate = try mtime(scan.metadataURL), thumbDate = try mtime(scan.thumbnailURL)
        await ScanPostProcessor.backfill([scan])
        XCTAssertEqual(try Data(contentsOf: scan.metadataURL), json)
        XCTAssertEqual(try mtime(scan.metadataURL), jsonDate)
        XCTAssertEqual(try mtime(scan.thumbnailURL), thumbDate)
    }

    func testReconstructionReplacesOldResults() async throws {
        let scan = try await makeScan(model: true, image: false)
        try ScanMetadataFile.update(folder: scan.folder) {
            $0.metrics = MeshMetrics(widthMM: 1, heightMM: 1, depthMM: 1, surfaceCM2: 1, volumeCM3: 1, triangles: 1)
            $0.quality = ScanQuality(verdict: .poor, reasons: ["old"])
            $0.thumbnailStyle = ScanThumbnail.styleVersion
        }
        try Data("old".utf8).write(to: scan.thumbnailURL)
        // Thumbnail newer than the model, metrics present: a backfill would do nothing.
        XCTAssertTrue(ScanPostProcessor.pending(folder: scan.folder).isEmpty)

        let fresh = ReconstructionStats(shotsTaken: 10, shotsUsed: 10, skippedSamples: 0, invalidSamples: 0,
                                        stitchingIncomplete: false, automaticDownsampling: true,
                                        sparsePoints: nil, keepSurroundings: true)
        await ScanPostProcessor.processReconstruction(scan: scan, stats: fresh)

        let meta = ScanMetadataFile.load(folder: scan.folder)
        XCTAssertEqual(meta.reconstruction, fresh)
        XCTAssertEqual(meta.quality, ScanQuality(verdict: .good, reasons: []))
        XCTAssertEqual(try XCTUnwrap(meta.metrics).widthMM, 100, accuracy: 1e-3)
        XCTAssertNotEqual(try Data(contentsOf: scan.thumbnailURL), Data("old".utf8))
        _ = try MetricsThumbnailTests.readPNG(scan.thumbnailURL)
    }

    func testThumbnailPendingWhenStoredStyleDiffers() async throws {
        let scan = try await makeScan(model: true, image: false)
        try ScanMetadataFile.update(folder: scan.folder) {
            $0.metrics = MeshMetrics(widthMM: 1, heightMM: 1, depthMM: 1, surfaceCM2: 1, volumeCM3: 1, triangles: 1)
            $0.thumbnailStyle = ScanThumbnail.styleVersion - 1
        }
        try Data("old".utf8).write(to: scan.thumbnailURL)
        XCTAssertEqual(ScanPostProcessor.pending(folder: scan.folder),
                       ScanPostProcessor.Pending(metrics: false, thumbnail: true, quality: false))
        try ScanMetadataFile.update(folder: scan.folder) { $0.thumbnailStyle = nil }
        XCTAssertTrue(ScanPostProcessor.pending(folder: scan.folder).thumbnail, "no recorded style counts as old")
        try ScanMetadataFile.update(folder: scan.folder) { $0.thumbnailStyle = ScanThumbnail.styleVersion }
        XCTAssertFalse(ScanPostProcessor.pending(folder: scan.folder).thumbnail)
    }

    func testProcessRecordsStyleAndSecondRunDoesNothing() async throws {
        let scan = try await makeScan(model: true, image: false)
        try ScanMetadataFile.update(folder: scan.folder) {
            $0.metrics = MeshMetrics(widthMM: 1, heightMM: 1, depthMM: 1, surfaceCM2: 1, volumeCM3: 1, triangles: 1)
            $0.name = "Keep"
        }
        try Data("old".utf8).write(to: scan.thumbnailURL)
        XCTAssertTrue(ScanPostProcessor.pending(folder: scan.folder).thumbnail)

        await ScanPostProcessor.process(scan: scan)

        let meta = ScanMetadataFile.load(folder: scan.folder)
        XCTAssertEqual(meta.thumbnailStyle, ScanThumbnail.styleVersion)
        XCTAssertEqual(meta.name, "Keep")
        _ = try MetricsThumbnailTests.readPNG(scan.thumbnailURL)
        XCTAssertTrue(ScanPostProcessor.pending(folder: scan.folder).isEmpty)

        let json = try Data(contentsOf: scan.metadataURL)
        let thumbDate = try mtime(scan.thumbnailURL)
        await ScanPostProcessor.process(scan: scan)
        XCTAssertEqual(try Data(contentsOf: scan.metadataURL), json)
        XCTAssertEqual(try mtime(scan.thumbnailURL), thumbDate)
    }

    func testImagesOnlyScanGetsImageThumbnailAndNoMetrics() async throws {
        let scan = try await makeScan(model: false, image: true)
        XCTAssertEqual(ScanPostProcessor.pending(folder: scan.folder),
                       ScanPostProcessor.Pending(metrics: false, thumbnail: true, quality: false))
        await ScanPostProcessor.process(scan: scan)
        let px = MetricsThumbnailTests.pixels(try MetricsThumbnailTests.readPNG(scan.thumbnailURL))
        XCTAssertGreaterThan(px[0].y, 200)
        XCTAssertNil(ScanMetadataFile.load(folder: scan.folder).metrics)
        XCTAssertFalse(FileManager.default.fileExists(atPath: scan.metadataURL.path), "nothing to write, no scan.json")
    }

    func testEmptyScanHasNothingPending() async throws {
        let scan = try await makeScan(model: false, image: false)
        XCTAssertTrue(ScanPostProcessor.pending(folder: scan.folder).isEmpty)
    }

    func testStatsWithoutShotsLeaveNothingPending() async throws {
        let scan = try await makeScan(model: false, image: false)
        try ScanMetadataFile.update(folder: scan.folder) {
            $0.reconstruction = ReconstructionStats(shotsTaken: 0, shotsUsed: nil, skippedSamples: 0, invalidSamples: 0,
                                                    stitchingIncomplete: false, automaticDownsampling: false,
                                                    sparsePoints: nil, keepSurroundings: false)
        }
        XCTAssertTrue(ScanPostProcessor.pending(folder: scan.folder).isEmpty)
    }
}
