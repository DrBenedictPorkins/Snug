import XCTest
@testable import Snug

final class ExportLogicTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)
    private func later(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

    private func rows(model: Bool, images: Int, state: ExportState = .init(), stl: Bool = true) -> [ExportRowModel] {
        ExportLogic.rows(hasModel: model, imageCount: images, state: state, canExportSTL: stl)
    }

    // MARK: Row list

    func testModelAndImages() {
        XCTAssertEqual(rows(model: true, images: 3).map(\.kind), [.mesh, .usdz, .images])
    }

    func testModelOnly() {
        XCTAssertEqual(rows(model: true, images: 0).map(\.kind), [.mesh, .usdz])
    }

    func testImagesOnly() {
        XCTAssertEqual(rows(model: false, images: 3).map(\.kind), [.images])
    }

    func testNothing() {
        XCTAssertTrue(rows(model: false, images: 0).isEmpty)
        XCTAssertEqual(ExportLogic.nothingToExport, "Nothing to export yet.")
    }

    // MARK: Text

    func testInitialSubtitles() {
        let r = rows(model: true, images: 1)
        XCTAssertEqual(r[0].title, "STL for CAD")
        XCTAssertEqual(r[0].subtitle, "Millimetres")
        XCTAssertEqual(r[1].title, "USDZ model")
        XCTAssertEqual(r[1].subtitle, "Original, metres")
        XCTAssertEqual(r[2].title, "Images for Mac reconstruction")
        XCTAssertEqual(r[2].subtitle, "1 image, zip")
    }

    func testPreparedMeshSubtitleWithBox() {
        var s = ExportState()
        s.mesh = PreparedMesh(url: URL(filePath: "/x.stl"), isSTL: true, sizeMM: [10, 20.04, 30], bytes: 2_000_000)
        let r = rows(model: true, images: 0, state: s)
        XCTAssertEqual(r[0].subtitle, "10.0 x 20.0 x 30.0 mm, \(ExportLogic.fileSize(2_000_000))")
        XCTAssertNil(r[0].footnote)
    }

    func testMeshFoundOnDiskHasNoBox() {
        var s = ExportState()
        s.mesh = PreparedMesh(url: URL(filePath: "/x.stl"), isSTL: true, sizeMM: nil, bytes: 5_000)
        XCTAssertEqual(rows(model: true, images: 0, state: s)[0].subtitle,
                       "Millimetres, \(ExportLogic.fileSize(5_000))")
    }

    func testOBJTitleAndFootnote() {
        var s = ExportState()
        XCTAssertEqual(rows(model: true, images: 0, state: s, stl: false)[0].title, "OBJ for CAD")
        XCTAssertNil(rows(model: true, images: 0, state: s, stl: false)[0].footnote)
        s.mesh = PreparedMesh(url: URL(filePath: "/x.obj"), isSTL: false, sizeMM: [1, 2, 3], bytes: 10)
        let r = rows(model: true, images: 0, state: s, stl: false)[0]
        XCTAssertEqual(r.title, "OBJ for CAD")
        XCTAssertEqual(r.footnote, "STL export unavailable on this device; exported OBJ (millimetres).")
    }

    func testUSDZSubtitleWithSize() {
        var s = ExportState()
        s.usdzBytes = 1_500_000
        XCTAssertEqual(rows(model: true, images: 0, state: s)[1].subtitle,
                       "Original, metres, \(ExportLogic.fileSize(1_500_000))")
    }

    func testImagesSubtitles() {
        var s = ExportState()
        s.preparing = [.images]
        var r = rows(model: false, images: 12, state: s)[0]
        XCTAssertEqual(r.subtitle, "Zipping 12 images")
        XCTAssertTrue(r.isPreparing)
        s.preparing = []
        s.zip = PreparedFile(url: URL(filePath: "/z.zip"), bytes: 3_000)
        r = rows(model: false, images: 12, state: s)[0]
        XCTAssertEqual(r.subtitle, "12 images, zip, \(ExportLogic.fileSize(3_000))")
        XCTAssertFalse(r.isPreparing)
    }

    func testErrorShownOnItsRowOnly() {
        var s = ExportState()
        s.errors[.images] = "Images zip failed: x"
        let r = rows(model: true, images: 2, state: s)
        XCTAssertEqual(r.map(\.error), [nil, nil, "Images zip failed: x"])
    }

    func testAvailableURLs() {
        let model = URL(filePath: "/m.usdz")
        var s = ExportState()
        XCTAssertEqual(ExportLogic.availableURLs(modelURL: model, hasModel: true, state: s), [model])
        s.mesh = PreparedMesh(url: URL(filePath: "/m.stl"), isSTL: true, sizeMM: nil, bytes: 1)
        s.zip = PreparedFile(url: URL(filePath: "/z.zip"), bytes: 1)
        XCTAssertEqual(ExportLogic.availableURLs(modelURL: model, hasModel: true, state: s).map(\.lastPathComponent),
                       ["m.stl", "m.usdz", "z.zip"])
        XCTAssertEqual(ExportLogic.availableURLs(modelURL: model, hasModel: false, state: s).map(\.lastPathComponent),
                       ["z.zip"])
    }

    // MARK: Is-current rules

    func testMeshCurrent() {
        XCTAssertTrue(ExportLogic.isMeshCurrent(meshModified: later(10), modelModified: t0))
        XCTAssertTrue(ExportLogic.isMeshCurrent(meshModified: t0, modelModified: t0))
        XCTAssertFalse(ExportLogic.isMeshCurrent(meshModified: t0, modelModified: later(1)))
        XCTAssertFalse(ExportLogic.isMeshCurrent(meshModified: nil, modelModified: t0))
        XCTAssertFalse(ExportLogic.isMeshCurrent(meshModified: t0, modelModified: nil))
    }

    func testZipCurrent() {
        XCTAssertTrue(ExportLogic.isZipCurrent(zipModified: later(10), imagesFolderModified: t0,
                                               imageFileModified: [t0, later(5)]))
        // Folder changed after the zip: image added or removed.
        XCTAssertFalse(ExportLogic.isZipCurrent(zipModified: later(10), imagesFolderModified: later(11),
                                                imageFileModified: [t0]))
        // A file replaced after the zip.
        XCTAssertFalse(ExportLogic.isZipCurrent(zipModified: later(10), imagesFolderModified: t0,
                                                imageFileModified: [t0, later(11)]))
        XCTAssertFalse(ExportLogic.isZipCurrent(zipModified: nil, imagesFolderModified: t0, imageFileModified: []))
        XCTAssertFalse(ExportLogic.isZipCurrent(zipModified: t0, imagesFolderModified: nil, imageFileModified: []))
        XCTAssertTrue(ExportLogic.isZipCurrent(zipModified: t0, imagesFolderModified: t0, imageFileModified: []))
    }

    // MARK: Disk detection

    func testInspectFindsCurrentFilesAndRejectsStale() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "ExportLogic-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appending(path: "2026-11-20_101500_object")
        let fm = FileManager.default
        try fm.createDirectory(at: folder.appending(path: "Images"), withIntermediateDirectories: true)
        try fm.createDirectory(at: folder.appending(path: "Export"), withIntermediateDirectories: true)
        try Data("a".utf8).write(to: folder.appending(path: "Images/1.jpg"))
        try Data("model".utf8).write(to: folder.appending(path: "model.usdz"))
        let scan = try XCTUnwrap(Scan(folder: folder))

        func set(_ date: Date, _ path: String) throws {
            try fm.setAttributes([.modificationDate: date], ofItemAtPath: folder.appending(path: path).path)
        }
        let stl = "Export/\(scan.name)_mm.stl"
        let zip = "Export/\(scan.name)_Images.zip"
        try Data("stl".utf8).write(to: folder.appending(path: stl))
        try Data("zip".utf8).write(to: folder.appending(path: zip))

        try set(t0, "model.usdz"); try set(t0, "Images/1.jpg"); try set(t0, "Images")
        try set(later(10), stl); try set(later(10), zip)
        var found = ExportDisk.inspect(scan: scan, canExportSTL: true)
        XCTAssertEqual(found.mesh?.url.lastPathComponent, "\(scan.name)_mm.stl")
        XCTAssertNil(found.mesh?.sizeMM)
        XCTAssertEqual(found.mesh?.bytes, 3)
        XCTAssertEqual(found.zip?.bytes, 3)
        XCTAssertEqual(found.usdzBytes, 5)

        // Model replaced after the mesh was written; image added after the zip was written.
        try set(later(20), "model.usdz"); try set(later(20), "Images")
        found = ExportDisk.inspect(scan: scan, canExportSTL: true)
        XCTAssertNil(found.mesh)
        XCTAssertNil(found.zip)
    }

    func testImagesZipWritesOnceThenReuses() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "ExportLogic-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appending(path: "2026-11-20_101500_object")
        let fm = FileManager.default
        try fm.createDirectory(at: folder.appending(path: "Images"), withIntermediateDirectories: true)
        try Data("a".utf8).write(to: folder.appending(path: "Images/1.jpg"))
        try fm.setAttributes([.modificationDate: t0], ofItemAtPath: folder.appending(path: "Images/1.jpg").path)
        try fm.setAttributes([.modificationDate: t0], ofItemAtPath: folder.appending(path: "Images").path)
        let scan = try XCTUnwrap(Scan(folder: folder))

        let first = try ExportDisk.imagesZip(scan: scan)
        XCTAssertEqual(first.lastPathComponent, "\(scan.name)_Images.zip")
        try fm.setAttributes([.modificationDate: later(10)], ofItemAtPath: first.path)
        let second = try ExportDisk.imagesZip(scan: scan)
        XCTAssertEqual(second, first)
        XCTAssertEqual(ExportDisk.modified(second), later(10), "a current zip is not rewritten")
    }
}
