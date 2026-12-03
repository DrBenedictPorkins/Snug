import XCTest
import SwiftUI
@testable import Snug

/// SwiftUI re-creates the screen struct and discards its initial state value. A 3D viewer made there is a
/// second RealityKit view with no size and no window; on a device RealityKit then stops drawing the visible one.
@MainActor
final class ViewerLifetimeTests: XCTestCase {
    func testCreatingASessionDoesNotCreateAViewer() {
        let before = ViewerController.createdCount
        _ = MeasureSession()
        XCTAssertEqual(ViewerController.createdCount, before)
    }

    func testCreatingTheScreenDoesNotCreateAViewer() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "ViewerLifetime-\(UUID().uuidString)")
        let folder = root.appending(path: "2026-11-20_101500_object")
        try FileManager.default.createDirectory(at: folder.appending(path: "Images"), withIntermediateDirectories: true)
        try Data("a".utf8).write(to: folder.appending(path: "Images/1.jpg"))
        let scan = try XCTUnwrap(ScanStore(root: root).scans.first)
        let before = ViewerController.createdCount
        for mode in [MeasureMode.points, .faces] {
            for _ in 0..<5 { _ = ScanViewerScreen(scan: scan, mode: mode) }
        }
        XCTAssertEqual(ViewerController.createdCount, before)
    }

    func testAUsedSessionCreatesExactlyOneViewer() {
        let before = ViewerController.createdCount
        let session = MeasureSession()
        _ = session.viewer
        _ = session.viewer
        XCTAssertEqual(ViewerController.createdCount, before + 1)
    }
}
