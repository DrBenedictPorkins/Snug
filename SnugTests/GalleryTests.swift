import XCTest
@testable import Snug

final class GalleryTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appending(path: "snug-gallery-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
    }

    /// Creates a scan folder. `stamp` is yyyy-MM-dd_HHmmss.
    private func makeScan(_ stamp: String, mode: ScanMode = .object, name: String? = nil, project: String? = nil,
                          tags: [String] = [], metrics: MeshMetrics? = nil, hasModel: Bool = false,
                          images: Int = 0) throws -> Scan {
        let folder = root.appending(path: "\(stamp)_\(mode.rawValue)", directoryHint: .isDirectory)
        let imagesFolder = folder.appending(path: "Images", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: imagesFolder, withIntermediateDirectories: true)
        for i in 0..<images { try Data([1]).write(to: imagesFolder.appending(path: "\(i).heic")) }
        if hasModel { try Data([1]).write(to: folder.appending(path: "model.usdz")) }
        var m = ScanMetadata()
        m.name = name
        m.project = project
        m.tags = tags
        m.metrics = metrics
        try ScanMetadataFile.save(m, folder: folder)
        return try XCTUnwrap(Scan(folder: folder))
    }

    private func metrics(w: Double, h: Double, d: Double) -> MeshMetrics {
        MeshMetrics(widthMM: w, heightMM: h, depthMM: d, surfaceCM2: 1, volumeCM3: nil, triangles: 1)
    }

    // MARK: Sections

    func testSectionsOrderAndUnfiledLast() throws {
        let a = try makeScan("2026-11-01_100000", project: "garage")
        let b = try makeScan("2026-11-02_100000", project: "Bracket")
        let c = try makeScan("2026-11-03_100000")
        let d = try makeScan("2026-11-04_100000", project: "garage")
        let sections = GalleryLogic.sections([a, b, c, d])
        XCTAssertEqual(sections.map(\.title), ["Bracket", "garage", "Unfiled"])
        XCTAssertEqual(sections[1].scans.map(\.id), [d.id, a.id], "newest first")
        XCTAssertNil(sections[2].project)
        XCTAssertEqual(sections[1].countText, "2 scans")
        XCTAssertEqual(sections[0].countText, "1 scan")
    }

    func testSectionsOmitEmptyUnfiledAndEmptyInput() throws {
        let a = try makeScan("2026-11-01_100000", project: "P")
        XCTAssertEqual(GalleryLogic.sections([a]).map(\.title), ["P"])
        XCTAssertTrue(GalleryLogic.sections([]).isEmpty)
    }

    func testSectionsSortsByDateEvenIfInputIsNot() throws {
        let old = try makeScan("2026-11-01_100000")
        let new = try makeScan("2026-11-09_100000")
        XCTAssertEqual(GalleryLogic.sections([old, new])[0].scans.map(\.id), [new.id, old.id])
    }

    func testBlankProjectIsUnfiled() throws {
        let a = try makeScan("2026-11-01_100000", project: "   ")
        XCTAssertEqual(GalleryLogic.sections([a]).map(\.title), ["Unfiled"])
    }

    // MARK: Search

    func testSearchMatchesTitleProjectTagsCaseInsensitive() throws {
        let a = try makeScan("2026-11-01_100000", name: "Door Hook", project: "Garage", tags: ["Steel"])
        let b = try makeScan("2026-11-02_100000", name: nil)
        XCTAssertEqual(GalleryLogic.filter([a, b], query: "door").map(\.id), [a.id])
        XCTAssertEqual(GalleryLogic.filter([a, b], query: "GARAGE").map(\.id), [a.id])
        XCTAssertEqual(GalleryLogic.filter([a, b], query: "steel").map(\.id), [a.id])
        XCTAssertEqual(GalleryLogic.filter([a, b], query: "nothing").count, 0)
        XCTAssertEqual(GalleryLogic.filter([a, b], query: "  ").count, 2, "blank query keeps everything")
        // An unnamed scan is found by its date text.
        XCTAssertEqual(GalleryLogic.filter([a, b], query: "2026").map(\.id), [b.id])
    }

    // MARK: Card text

    func testSizeTextRoundsToWholeMillimetresWidthDepthHeight() {
        XCTAssertEqual(GalleryLogic.sizeText(metrics(w: 142.3, h: 38.4, d: 60.1)), "142 x 60 x 38 mm")
        XCTAssertEqual(GalleryLogic.sizeText(metrics(w: 0.5, h: 99.5, d: 1.49)), "1 x 1 x 100 mm")
    }

    func testSubtitle() {
        let m = metrics(w: 10, h: 30, d: 20)
        XCTAssertEqual(GalleryLogic.subtitle(metrics: m, hasModel: true, imageCount: 5), .size("10 x 20 x 30 mm"))
        XCTAssertEqual(GalleryLogic.subtitle(metrics: nil, hasModel: false, imageCount: 5), .notReconstructed)
        XCTAssertEqual(GalleryLogic.subtitle(metrics: nil, hasModel: false, imageCount: 0), .noImages)
        XCTAssertEqual(GalleryLogic.subtitle(metrics: nil, hasModel: true, imageCount: 5), .none)
        XCTAssertNil(CardSubtitle.none.text)
        XCTAssertEqual(CardSubtitle.notReconstructed.text, "Not reconstructed")
    }

    func testSubtitleForScan() throws {
        let a = try makeScan("2026-11-01_100000", images: 3)
        XCTAssertEqual(GalleryLogic.subtitle(for: a), .notReconstructed)
        let b = try makeScan("2026-11-02_100000", metrics: metrics(w: 1, h: 3, d: 2), hasModel: true)
        XCTAssertEqual(GalleryLogic.subtitle(for: b), .size("1 x 2 x 3 mm"))
    }

    func testDeleteTexts() {
        XCTAssertEqual(GalleryLogic.deleteTitle(count: 1), "Delete 1 scan?")
        XCTAssertEqual(GalleryLogic.deleteTitle(count: 4), "Delete 4 scans?")
    }

    // MARK: Normalising and tags

    func testNormalized() {
        XCTAssertNil(GalleryLogic.normalized("  \n"))
        XCTAssertEqual(GalleryLogic.normalized("  Hook "), "Hook")
    }

    func testTagToggleSemantics() throws {
        let a = try makeScan("2026-11-01_100000", tags: ["x", "y"])
        let b = try makeScan("2026-11-02_100000", tags: ["x"])
        XCTAssertTrue(GalleryLogic.allHave(tag: "x", in: [a, b]))
        XCTAssertFalse(GalleryLogic.allHave(tag: "y", in: [a, b]))
        XCTAssertFalse(GalleryLogic.allHave(tag: "x", in: []))
        // All have it: toggling removes from all. Some have it: toggling adds to all.
        XCTAssertFalse(GalleryLogic.toggledPresence(of: "x", in: [a, b]))
        XCTAssertTrue(GalleryLogic.toggledPresence(of: "y", in: [a, b]))
        XCTAssertTrue(GalleryLogic.toggledPresence(of: "z", in: [a, b]))

        XCTAssertEqual(GalleryLogic.setting("y", present: true, in: ["x"]), ["x", "y"])
        XCTAssertEqual(GalleryLogic.setting("y", present: true, in: ["y", "x"]), ["y", "x"], "no duplicate")
        XCTAssertEqual(GalleryLogic.setting("x", present: false, in: ["x", "y"]), ["y"])
        XCTAssertEqual(GalleryLogic.setting("q", present: false, in: ["x"]), ["x"])
    }

    func testOfferedTagsKeepsSeenAndSorts() {
        XCTAssertEqual(GalleryLogic.offeredTags(inUse: ["b", "A"], seen: ["c", "b"]), ["A", "b", "c"])
    }

    func testAllInProject() throws {
        let a = try makeScan("2026-11-01_100000", project: "P")
        let b = try makeScan("2026-11-02_100000")
        XCTAssertTrue(GalleryLogic.allIn(project: "P", scans: [a]))
        XCTAssertFalse(GalleryLogic.allIn(project: "P", scans: [a, b]))
        XCTAssertTrue(GalleryLogic.allIn(project: nil, scans: [b]))
        XCTAssertFalse(GalleryLogic.allIn(project: nil, scans: []))
    }

    // MARK: Selection

    func testSelectionTitleAndSectionToggle() {
        XCTAssertEqual(GalleryLogic.selectionTitle(count: 2), "2 selected")
        let u1 = URL(filePath: "/a"), u2 = URL(filePath: "/b"), u3 = URL(filePath: "/c")
        XCTAssertEqual(GalleryLogic.toggledSelection([u3], section: [u1, u2]), [u1, u2, u3])
        XCTAssertEqual(GalleryLogic.toggledSelection([u1], section: [u1, u2]), [u1, u2], "partial selects all")
        XCTAssertEqual(GalleryLogic.toggledSelection([u1, u2, u3], section: [u1, u2]), [u3], "all selected clears")
        XCTAssertEqual(GalleryLogic.toggledSelection([u1], section: []), [u1])
    }

    // MARK: Store round trip through the logic

    @MainActor
    func testMoveRenameAndTagThroughStore() throws {
        _ = try makeScan("2026-11-01_100000", name: "One", tags: ["x"])
        _ = try makeScan("2026-11-02_100000", name: "Two")
        let store = ScanStore(root: root)
        XCTAssertEqual(store.scans.count, 2)

        try store.update(store.scans) { $0.project = GalleryLogic.normalized("  Brackets ") }
        XCTAssertEqual(GalleryLogic.sections(store.scans).map(\.title), ["Brackets"])

        let all = store.scans
        try store.update(all) { $0.tags = GalleryLogic.setting("x", present: GalleryLogic.toggledPresence(of: "x", in: all), in: $0.tags) }
        XCTAssertTrue(GalleryLogic.allHave(tag: "x", in: store.scans), "some had it, so it was added to all")
        let all2 = store.scans
        try store.update(all2) { $0.tags = GalleryLogic.setting("x", present: GalleryLogic.toggledPresence(of: "x", in: all2), in: $0.tags) }
        XCTAssertEqual(store.tags, [], "all had it, so it was removed from all")

        let one = try XCTUnwrap(store.scans.first { $0.metadata.name == "One" })
        try store.update(one) { $0.name = GalleryLogic.normalized("   ") }
        let renamed = store.current(one)
        XCTAssertNil(renamed.metadata.name)
        XCTAssertEqual(renamed.title, ScanRowInfo.dateText(renamed.date), "empty name falls back to the date")
    }

    // MARK: Export

    @MainActor
    func testExportZipsImagesAndReportsScanWithNothing() async throws {
        let withImages = try makeScan("2026-11-01_100000", name: "Imgs", images: 2)
        let empty = try makeScan("2026-11-02_100000", name: "Empty")
        var steps: [[Int]] = []
        let outcome = await GalleryExport.run([withImages, empty]) { steps.append([$0, $1]) }
        XCTAssertEqual(steps, [[1, 2], [2, 2]])
        XCTAssertEqual(outcome.urls.map(\.lastPathComponent), ["\(withImages.name)_Images.zip"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: outcome.urls[0].path))
        XCTAssertEqual(outcome.failures.map(\.title), ["Empty"])
        XCTAssertTrue(outcome.failureMessage.contains("Empty: No model and no images."))
    }

    @MainActor
    func testExportReportsUnreadableModelButStillZips() async throws {
        let scan = try makeScan("2026-11-01_100000", name: "Bad", hasModel: true, images: 1)
        let outcome = await GalleryExport.run([scan]) { _, _ in }
        XCTAssertEqual(outcome.failures.count, 1, "model.usdz is one byte, not a model")
        XCTAssertEqual(outcome.urls.map(\.lastPathComponent), ["\(scan.name)_Images.zip"], "zip still produced")
    }
}
