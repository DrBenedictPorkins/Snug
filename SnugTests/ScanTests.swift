import XCTest
@testable import Snug

final class ScanTests: XCTestCase {
    func testFolderNameRoundTrip() throws {
        let date = Scan.dateFormatter.date(from: "2026-11-13_193000")!
        let name = Scan.folderName(date: date, mode: .area)
        XCTAssertEqual(name, "2026-11-13_193000_area")
        let scan = try XCTUnwrap(Scan(folder: URL(filePath: "/tmp/\(name)")))
        XCTAssertEqual(scan.mode, .area)
        XCTAssertEqual(scan.date, date)
        XCTAssertNil(Scan(folder: URL(filePath: "/tmp/junk")))
    }

    func testDistanceMM() {
        let m = SnugMeasurement(label: "x", pointA: .zero, pointB: [0.03, 0.04, 0])
        XCTAssertEqual(m.distanceMM, 50, accuracy: 1e-4)
    }
}
