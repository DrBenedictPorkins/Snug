import XCTest
@testable import Snug

final class GalleryExportConfirmTests: XCTestCase {
    func testTitleSingularAndPlural() {
        XCTAssertEqual(GalleryExport.confirmTitle(count: 1), "Export 1 scan?")
        XCTAssertEqual(GalleryExport.confirmTitle(count: 5), "Export 5 scans?")
    }

    func testMessageUsesFileSize() {
        XCTAssertEqual(GalleryExport.confirmMessage(bytes: 0),
                       "About \(ExportLogic.fileSize(0)) of models and photos. Larger exports take longer.")
    }

    func testSourceBytesSumsModelAndPhotosAcrossScans() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: "GalleryExport-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }

        let a = root.appending(path: "2026-11-20_101500_object")
        try fm.createDirectory(at: a.appending(path: "Images"), withIntermediateDirectories: true)
        try Data(count: 100).write(to: a.appending(path: "Images/1.jpg"))
        try Data(count: 50).write(to: a.appending(path: "Images/2.jpg"))
        try Data(count: 1000).write(to: a.appending(path: "model.usdz"))

        let b = root.appending(path: "2026-11-21_101500_area")
        try fm.createDirectory(at: b.appending(path: "Images"), withIntermediateDirectories: true)
        try Data(count: 7).write(to: b.appending(path: "Images/1.jpg"))

        let scans = try [XCTUnwrap(Scan(folder: a)), XCTUnwrap(Scan(folder: b))]
        XCTAssertEqual(GalleryExport.sourceBytes(scans), 1157)
        XCTAssertEqual(GalleryExport.sourceBytes([]), 0)
    }
}
