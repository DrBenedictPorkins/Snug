import XCTest
import SwiftUI
@testable import Snug

/// Hosts ScanViewerScreen in a window and writes PNGs when SNUG_SNAPSHOT_DIR is set.
/// Without it the test only checks that the screen builds and lays out.
@MainActor
final class ViewerSnapshotTests: XCTestCase {
    nonisolated(unsafe) static var keep: [(UIWindow, ScanStore)] = []

    private static func find<T: UIView>(_ type: T.Type, in view: UIView) -> T? {
        if let v = view as? T { return v }
        for sub in view.subviews { if let v = find(type, in: sub) { return v } }
        return nil
    }

    private func seed(model: Bool, withMetrics: Bool) throws -> (ScanStore, Scan) {
        let root = FileManager.default.temporaryDirectory.appending(path: "ViewerSnap-\(UUID().uuidString)")
        let folder = root.appending(path: "2026-11-20_101500_object")
        let fm = FileManager.default
        try fm.createDirectory(at: folder.appending(path: "Images"), withIntermediateDirectories: true)
        try Data("a".utf8).write(to: folder.appending(path: "Images/1.jpg"))
        if model {
            // Set TEST_RUNNER_SNUG_REAL_MODEL to a USDZ path to run; skipped otherwise.
            guard let path = ProcessInfo.processInfo.environment["SNUG_REAL_MODEL"],
                  fm.fileExists(atPath: path) else {
                throw XCTSkip("SNUG_REAL_MODEL not set")
            }
            try fm.copyItem(at: URL(filePath: path), to: folder.appending(path: "model.usdz"))
        }
        if withMetrics {
            var m = ScanMetadata()
            m.name = "Door top edge"
            m.metrics = MeshMetrics(widthMM: 142.3, heightMM: 38.4, depthMM: 60.1, surfaceCM2: 318, volumeCM3: 214, triangles: 49870)
            m.reconstruction = ReconstructionStats(shotsTaken: 86, shotsUsed: 84, skippedSamples: 2, invalidSamples: 0,
                                                   stitchingIncomplete: false, automaticDownsampling: false,
                                                   sparsePoints: nil, keepSurroundings: false)
            m.quality = ScanQuality(verdict: .check, reasons: ["Top is not covered."])
            try ScanMetadataFile.save(m, folder: folder)
        }
        if model {
            // Two measurements so the list, the selected row and both marker styles render.
            let ms = [SnugMeasurement(label: "A", pointA: [-0.05, 0.02, 0], pointB: [0.07, 0.02, 0.01]),
                      SnugMeasurement(label: "B", pointA: [0, 0.0, -0.06], pointB: [0, 0.08, -0.06])]
            try MeasurementFile.save(ms, to: folder.appending(path: "measurements.json"))
        }
        let store = ScanStore(root: root)
        return (store, try XCTUnwrap(store.scans.first))
    }

    /// Renders the screen in light and dark appearance.
    private func render(_ name: String, model: Bool, metrics: Bool, tab: ViewerTab, detent: PanelDetent,
                        unit: String = "mm", box: Bool = true) async throws {
        for (suffix, style) in [("light", UIUserInterfaceStyle.light), ("dark", .dark)] {
            try await render(name + "-" + suffix, style: style, model: model, metrics: metrics, tab: tab,
                             detent: detent, unit: unit, box: box)
        }
    }

    private func render(_ name: String, style: UIUserInterfaceStyle, model: Bool, metrics: Bool, tab: ViewerTab,
                        detent: PanelDetent, unit: String, box: Bool) async throws {
        UserDefaults.standard.set(unit, forKey: "lengthUnit")
        UserDefaults.standard.set(box, forKey: "showBoundingBox")
        let (store, scan) = try seed(model: model, withMetrics: metrics)
        let view = NavigationStack {
            ScanViewerScreen(scan: scan, tab: tab, detent: detent)
        }.environment(store)
        let host = UIHostingController(rootView: view)
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        window.overrideUserInterfaceStyle = style
        // Kept alive for the whole run: tearing several RealityKit views down in one
        // simulator process crashes inside Metal reflection cleanup.
        Self.keep.append((window, store))
        window.backgroundColor = .clear
        host.view.backgroundColor = .clear
        window.rootViewController = host
        window.makeKeyAndVisible()
        try await Task.sleep(for: .seconds(model ? 4 : 1))
        guard let dir = ProcessInfo.processInfo.environment["SNUG_SNAPSHOT_DIR"] ?? UserDefaults.standard.string(forKey: "SNUG_SNAPSHOT_DIR") else { return }
        // drawHierarchy does not capture RealityKit's Metal content. Two files are written:
        // "<name>.png" is the hierarchy (panel, labels, toolbar; viewer area empty) and
        // "<name>-model.png" adds ARView.snapshot over the viewer area (model and box; labels covered).
        let img = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        if let arView = Self.find(ViewerARView.self, in: window) {
            let shot: UIImage? = await withCheckedContinuation { c in
                arView.snapshot(saveToHDR: false) { c.resume(returning: $0) }
            }
            let frame = arView.convert(arView.bounds, to: window)
            let combined = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                img.draw(in: window.bounds)
                shot?.draw(in: frame)
            }
            try combined.pngData()?.write(to: URL(fileURLWithPath: dir).appending(path: "\(name)-model.png"))
        }
        try img.pngData()?.write(to: URL(fileURLWithPath: dir).appending(path: "\(name).png"))
    }

    func testSizeHalf() async throws { try await render("size-half", model: true, metrics: true, tab: .size, detent: .half) }
    func testSizeCollapsed() async throws { try await render("size-collapsed", model: true, metrics: true, tab: .size, detent: .collapsed) }
    func testSizeInch() async throws { try await render("size-inch", model: true, metrics: true, tab: .size, detent: .half, unit: "in") }
    func testSizeNoMetricsNoBox() async throws { try await render("size-nometrics-nobox", model: true, metrics: false, tab: .size, detent: .half, box: false) }
    func testMeasurementsTall() async throws { try await render("measurements-tall", model: true, metrics: true, tab: .measurements, detent: .tall) }
    func testExportHalf() async throws { try await render("export-half", model: true, metrics: true, tab: .export, detent: .half) }
    func testNoModel() async throws { try await render("nomodel", model: false, metrics: false, tab: .size, detent: .half) }
}
