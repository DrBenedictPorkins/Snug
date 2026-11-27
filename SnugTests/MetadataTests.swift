import XCTest
@testable import Snug

final class MetadataTests: XCTestCase {
    private func tempRoot() -> URL {
        FileManager.default.temporaryDirectory.appending(path: "snug-meta-\(UUID().uuidString)")
    }

    func testMissingFileLoadsEmpty() {
        let m = ScanMetadataFile.load(folder: tempRoot())
        XCTAssertNil(m.name)
        XCTAssertNil(m.project)
        XCTAssertEqual(m.tags, [])
        XCTAssertNil(m.metrics)
    }

    func testPartialAndUnknownKeysLoad() throws {
        let folder = tempRoot()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data(#"{"name":"Block","future":1}"#.utf8).write(to: ScanMetadataFile.url(in: folder))
        let m = ScanMetadataFile.load(folder: folder)
        XCTAssertEqual(m.name, "Block")
        XCTAssertEqual(m.tags, [])
    }

    func testRoundTrip() throws {
        let folder = tempRoot()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var m = ScanMetadata()
        m.name = "Door top edge"
        m.project = "Garage door hook"
        m.tags = ["garage"]
        m.metrics = MeshMetrics(widthMM: 142.3, heightMM: 38.4, depthMM: 60.1,
                                surfaceCM2: 318, volumeCM3: nil, triangles: 49870)
        m.reconstruction = ReconstructionStats(shotsTaken: 86, shotsUsed: 84, skippedSamples: 2, invalidSamples: 0,
                                               stitchingIncomplete: false, automaticDownsampling: false,
                                               sparsePoints: 41200, keepSurroundings: false)
        m.quality = ScanQuality(verdict: .good, reasons: [])
        try ScanMetadataFile.save(m, folder: folder)
        XCTAssertEqual(ScanMetadataFile.load(folder: folder), m)
    }

    @MainActor
    func testStoreUpdateTitleProjectTags() throws {
        let root = tempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ScanStore(root: root)
        let d1 = Scan.dateFormatter.date(from: "2026-11-13_100000")!
        let d2 = Scan.dateFormatter.date(from: "2026-11-13_110000")!
        let a = try store.createScan(mode: .object, date: d1)
        let b = try store.createScan(mode: .area, date: d2)
        XCTAssertEqual(a.title, ScanRowInfo.dateText(d1))
        XCTAssertNil(a.project)
        XCTAssertEqual(store.projects, [])

        try store.update(a) { $0.name = "  Block  "; $0.project = "Calibration"; $0.tags = ["cal"] }
        let freshA = store.current(a)
        XCTAssertEqual(freshA.title, "Block")
        XCTAssertEqual(freshA.project, "Calibration")
        XCTAssertNotEqual(freshA, a, "changed metadata must change the value so cards redraw")
        XCTAssertEqual(freshA.name, a.name, "the folder name does not change on rename")

        try store.update([a, b]) { $0.tags.append("shared") }
        XCTAssertEqual(store.current(a).metadata.tags, ["cal", "shared"])
        XCTAssertEqual(store.current(b).metadata.tags, ["shared"])
        XCTAssertEqual(store.tags, ["cal", "shared"])
        XCTAssertEqual(store.projects, ["Calibration"])

        try store.update(a) { $0.name = " "; $0.project = "" }
        XCTAssertEqual(store.current(a).title, ScanRowInfo.dateText(d1))
        XCTAssertNil(store.current(a).project)

        try store.delete([a, b])
        XCTAssertTrue(store.scans.isEmpty)
    }
}
