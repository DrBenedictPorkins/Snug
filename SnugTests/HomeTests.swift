import XCTest
@testable import Snug

final class HomeTests: XCTestCase {
    func testModelStatus() {
        XCTAssertEqual(ScanRowInfo.modelStatus(hasModel: true), "Model")
        XCTAssertEqual(ScanRowInfo.modelStatus(hasModel: false), "No model")
    }

    func testSummaryAndCounts() {
        XCTAssertEqual(ScanRowInfo.imageCountText(1), "1 image")
        XCTAssertEqual(ScanRowInfo.imageCountText(0), "0 images")
        XCTAssertEqual(ScanRowInfo.summary(mode: .area, imageCount: 42, hasModel: false),
                       "Area | 42 images | No model")
    }

    func testDateText() {
        let date = Scan.dateFormatter.date(from: "2026-11-13_193000")!
        let text = ScanRowInfo.dateText(date, locale: Locale(identifier: "en_US"), timeZone: .current)
        XCTAssertTrue(text.contains("Nov 13, 2026"), text)
        XCTAssertTrue(text.contains("7:30"), text)
    }

    func testActions() {
        XCTAssertEqual(ScanRowInfo.actions(hasModel: true, imageCount: 10), [.viewMeasure, .reconstructAgain, .export, .delete])
        XCTAssertEqual(ScanRowInfo.actions(hasModel: true, imageCount: 0), [.viewMeasure, .export, .delete])
        XCTAssertEqual(ScanRowInfo.actions(hasModel: false, imageCount: 10), [.reconstruct, .export, .delete])
        XCTAssertEqual(ScanRowInfo.actions(hasModel: false, imageCount: 0), [.export, .delete])
    }

    @MainActor
    func testStoreCreateReloadDelete() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "snug-home-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ScanStore(root: root)
        XCTAssertTrue(store.scans.isEmpty)

        let d1 = Scan.dateFormatter.date(from: "2026-11-13_100000")!
        let d2 = Scan.dateFormatter.date(from: "2026-11-13_110000")!
        let a = try store.createScan(mode: .object, date: d1)
        let b = try store.createScan(mode: .area, date: d2)
        XCTAssertEqual(store.scans.map(\.name), [b.name, a.name])
        XCTAssertEqual(a.imageCount, 0)
        XCTAssertFalse(a.hasModel)

        try Data([1]).write(to: a.modelURL)
        try Data([1]).write(to: a.imagesFolder.appending(path: "0.heic"))
        // Unrelated folder is ignored on reload.
        try FileManager.default.createDirectory(at: root.appending(path: "junk"), withIntermediateDirectories: true)
        store.reload()
        XCTAssertEqual(store.scans.count, 2)
        let freshA = try XCTUnwrap(store.scans.first { $0.id == a.id })
        XCTAssertTrue(freshA.hasModel)
        XCTAssertEqual(freshA.imageCount, 1)

        try store.delete(b)
        XCTAssertEqual(store.scans.map(\.name), [a.name])
        XCTAssertFalse(FileManager.default.fileExists(atPath: b.folder.path))
    }

    /// Status read at reload must reflect files written after the scan was created.
    @MainActor
    func testReloadPicksUpModelAndImages() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "HomeTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ScanStore(root: root)
        let scan = try store.createScan(mode: .object)
        XCTAssertEqual(store.scans.first?.imageCount, 0)
        XCTAssertEqual(store.scans.first?.hasModel, false)
        try Data("x".utf8).write(to: scan.imagesFolder.appending(path: "IMG_0001.HEIC"))
        try Data("x".utf8).write(to: scan.modelURL)
        store.reload()
        let fresh = try XCTUnwrap(store.scans.first)
        XCTAssertEqual(fresh.imageCount, 1)
        XCTAssertTrue(fresh.hasModel)
        XCTAssertNotEqual(fresh, scan, "changed status must change the value so rows redraw")
    }
}
