import XCTest
import simd
@testable import Snug

final class ViewerTests: XCTestCase {
    func testLengthFormatting() {
        XCTAssertEqual(UnitFormat.length(mm: 142.34, unit: .mm), "142.3 mm")
        XCTAssertEqual(UnitFormat.length(mm: 25.4, unit: .inch), "1.000 in")
        XCTAssertEqual(UnitFormat.length(mm: 142.3, unit: .inch), "5.602 in")
        XCTAssertEqual(UnitFormat.length(mm: 0, unit: .inch), "0.000 in")
    }

    func testAreaFormatting() {
        XCTAssertEqual(UnitFormat.area(cm2: 318, unit: .mm), "318.0 cm\u{00B2}")
        XCTAssertEqual(UnitFormat.area(cm2: 6.4516, unit: .inch), "1.00 in\u{00B2}")
        XCTAssertEqual(UnitFormat.area(cm2: 318, unit: .inch), "49.29 in\u{00B2}")
    }

    func testVolumeFormatting() {
        XCTAssertEqual(UnitFormat.volume(cm3: 214, unit: .mm), "214.0 cm\u{00B3}")
        XCTAssertEqual(UnitFormat.volume(cm3: 16.387064, unit: .inch), "1.00 in\u{00B3}")
        XCTAssertEqual(UnitFormat.volume(cm3: 214, unit: .inch), "13.06 in\u{00B3}")
    }

    func testUnitRawValues() {
        XCTAssertEqual(LengthUnit(rawValue: "mm"), .mm)
        XCTAssertEqual(LengthUnit(rawValue: "in"), .inch)
    }

    private let metrics = MeshMetrics(widthMM: 142.3, heightMM: 38.4, depthMM: 60.1,
                                      surfaceCM2: 318, volumeCM3: 214, triangles: 49870)

    func testRowsFullMetrics() {
        let rows = SizeRows.rows(metrics: metrics, hasModel: true, fallbackExtentsMM: nil, unit: .mm)
        XCTAssertEqual(rows, [
            .init(label: "Width", value: "142.3 mm"),
            .init(label: "Depth", value: "60.1 mm"),
            .init(label: "Height", value: "38.4 mm"),
            .init(label: "Volume", value: "214.0 cm\u{00B3}"),
            .init(label: "Surface area", value: "318.0 cm\u{00B2}"),
            .init(label: "Triangles", value: "49870"),
        ])
    }

    func testRowsOmitVolumeWhenNil() {
        var m = metrics
        m.volumeCM3 = nil
        let rows = SizeRows.rows(metrics: m, hasModel: true, fallbackExtentsMM: nil, unit: .inch)
        XCTAssertEqual(rows.map(\.label), ["Width", "Depth", "Height", "Surface area", "Triangles"])
        XCTAssertEqual(rows[0].value, "5.602 in")
        XCTAssertEqual(rows[3].value, "49.29 in\u{00B2}")
    }

    func testRowsWithoutMetricsUseViewerExtents() {
        let rows = SizeRows.rows(metrics: nil, hasModel: true,
                                 fallbackExtentsMM: [100, 20, 30], unit: .mm)
        XCTAssertEqual(rows, [
            .init(label: "Width", value: "100.0 mm"),
            .init(label: "Depth", value: "30.0 mm"),
            .init(label: "Height", value: "20.0 mm"),
        ])
        XCTAssertEqual(SizeRows.rows(metrics: nil, hasModel: true, fallbackExtentsMM: nil, unit: .mm), [])
    }

    func testNoRowsWithoutModel() {
        XCTAssertEqual(SizeRows.rows(metrics: metrics, hasModel: false, fallbackExtentsMM: [1, 2, 3], unit: .mm), [])
    }

    func testQualityLines() {
        let q = ScanQuality(verdict: .check, reasons: ["Top not covered.", "3 shots skipped."])
        let r = ReconstructionStats(shotsTaken: 86, shotsUsed: 84, skippedSamples: 2, invalidSamples: 0,
                                    stitchingIncomplete: false, automaticDownsampling: false,
                                    sparsePoints: nil, keepSurroundings: false)
        XCTAssertEqual(SizeRows.qualityLines(quality: q, reconstruction: r),
                       ["Scan quality: Check", "Top not covered.", "3 shots skipped.", "84 of 86 shots used"])
        XCTAssertEqual(SizeRows.qualityLines(quality: ScanQuality(verdict: .good, reasons: []), reconstruction: nil),
                       ["Scan quality: Good"])
        XCTAssertEqual(SizeRows.qualityLines(quality: ScanQuality(verdict: .poor, reasons: []), reconstruction: nil),
                       ["Scan quality: Poor"])
        var noUsed = r
        noUsed.shotsUsed = nil
        XCTAssertEqual(SizeRows.qualityLines(quality: nil, reconstruction: noUsed), [])
        XCTAssertEqual(SizeRows.qualityLines(quality: nil, reconstruction: r), ["84 of 86 shots used"])
    }

    func testNotReconstructedText() {
        XCTAssertEqual(SizeRows.notReconstructedText(imageCount: 12), "Not reconstructed. 12 images.")
        XCTAssertEqual(SizeRows.notReconstructedText(imageCount: 1), "Not reconstructed. 1 image.")
        XCTAssertEqual(SizeRows.notReconstructedText(imageCount: 0), "Not reconstructed. 0 images.")
    }

    func testLabelAnchorsAreEdgeMidpoints() {
        let lo = SIMD3<Float>(-1, 2, 3), hi = SIMD3<Float>(3, 4, 9)
        let a = BoxGeometry.labelAnchors(min: lo, max: hi)
        XCTAssertEqual(a.width, [1, 2, 9])    // along X, at min Y / max Z
        XCTAssertEqual(a.depth, [3, 2, 6])    // along Z, at max X / min Y
        XCTAssertEqual(a.height, [-1, 3, 9])  // along Y, at min X / max Z
    }

    func testBoxEdges() {
        let lo = SIMD3<Float>(0, 0, 0), hi = SIMD3<Float>(1, 2, 3)
        let edges = BoxGeometry.edges(min: lo, max: hi)
        XCTAssertEqual(edges.count, 12)
        var lengths: [Float: Int] = [:]
        for (a, b) in edges { lengths[simd_distance(a, b), default: 0] += 1 }
        XCTAssertEqual(lengths, [1: 4, 2: 4, 3: 4])
    }

    func testExtentsMM() {
        let e = BoxGeometry.extentsMM(min: [0, 0, 0], max: [0.1, 0.02, 0.03])
        XCTAssertEqual(e.x, 100, accuracy: 1e-4)
        XCTAssertEqual(e.y, 20, accuracy: 1e-4)
        XCTAssertEqual(e.z, 30, accuracy: 1e-4)
    }

    func testPanelDetents() {
        let h = PanelDetent.heights(total: 800, bottomInset: 34)
        XCTAssertEqual(h[.collapsed], PanelDetent.headerHeight + 34)
        XCTAssertLessThan(h[.collapsed]!, h[.half]!)
        XCTAssertLessThan(h[.half]!, h[.tall]!)
        XCTAssertEqual(PanelDetent.nearest(to: 0, heights: h), .collapsed)
        XCTAssertEqual(PanelDetent.nearest(to: h[.half]! + 5, heights: h), .half)
        XCTAssertEqual(PanelDetent.nearest(to: 5000, heights: h), .tall)
    }

    /// The viewer exposes world bounds in metres, and the box labels derive from them.
    @MainActor
    func testViewerBoundsAreWorldMetres() async throws {
        let url = try UnitFixture.cube(metersPerUnit: 0.01, size: 10)
        let controller = ViewerController()
        try await controller.load(url: url)
        let b = try XCTUnwrap(controller.worldBounds)
        let e = BoxGeometry.extentsMM(min: b.min, max: b.max)
        XCTAssertEqual(e.x, 100, accuracy: 0.1)
        XCTAssertEqual(e.y, 100, accuracy: 0.1)
        XCTAssertEqual(e.z, 100, accuracy: 0.1)
    }
}
