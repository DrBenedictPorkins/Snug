import XCTest
import SwiftUI
import RealityKit
@testable import Snug

/// Hosts ScanViewerScreen in a window and writes PNGs when SNUG_SNAPSHOT_DIR is set.
/// Without it the test only checks that the screen builds and lays out.
@MainActor
final class ViewerSnapshotTests: XCTestCase {
    nonisolated(unsafe) static var keep: [(UIWindow, ScanStore)] = []

    @MainActor
    private static func modelBounds(_ url: URL) throws -> (min: SIMD3<Float>, max: SIMD3<Float>) {
        let root = try Entity.load(contentsOf: url)
        let b = root.visualBounds(relativeTo: nil)
        return (b.min, b.max)
    }

    private static func find<T: UIView>(_ type: T.Type, in view: UIView) -> T? {
        if let v = view as? T { return v }
        for sub in view.subviews { if let v = find(type, in: sub) { return v } }
        return nil
    }

    private func seed(model: Bool, withMetrics: Bool, measurements: Bool = false, modelFile: URL? = nil) throws -> (ScanStore, Scan) {
        let root = FileManager.default.temporaryDirectory.appending(path: "ViewerSnap-\(UUID().uuidString)")
        let folder = root.appending(path: "2026-11-20_101500_object")
        let fm = FileManager.default
        try fm.createDirectory(at: folder.appending(path: "Images"), withIntermediateDirectories: true)
        try Data("a".utf8).write(to: folder.appending(path: "Images/1.jpg"))
        if model {
            // Set TEST_RUNNER_SNUG_REAL_MODEL to a USDZ path to run; skipped otherwise.
            if let modelFile {
                try fm.copyItem(at: modelFile, to: folder.appending(path: "model.usdz"))
            } else {
                guard let path = ProcessInfo.processInfo.environment["SNUG_REAL_MODEL"],
                      fm.fileExists(atPath: path) else {
                    throw XCTSkip("SNUG_REAL_MODEL not set")
                }
                try fm.copyItem(at: URL(filePath: path), to: folder.appending(path: "model.usdz"))
            }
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
        if model && measurements {
            // Points derived from the model's bounds (same space the viewer measures in), so they sit on it.
            let bounds = try Self.modelBounds(URL(fileURLWithPath: ProcessInfo.processInfo.environment["SNUG_REAL_MODEL"] ?? ""))
            func p(_ x: Float, _ y: Float, _ z: Float) -> SIMD3<Float> {
                bounds.min + (bounds.max - bounds.min) * SIMD3<Float>(x, y, z)
            }
            let ms = [SnugMeasurement(label: "M1", pointA: p(0.2, 0.55, 0.5), pointB: p(0.85, 0.55, 0.5)),
                      SnugMeasurement(label: "M2", pointA: p(0.5, 0.15, 0.3), pointB: p(0.5, 0.85, 0.3)),
                      SnugMeasurement(label: "M3", pointA: p(0.3, 0.7, 0.8), pointB: p(0.7, 0.4, 0.8))]
            try MeasurementFile.save(ms, to: folder.appending(path: "measurements.json"))
        }
        let store = ScanStore(root: root)
        return (store, try XCTUnwrap(store.scans.first))
    }

    /// Renders the screen in light and dark appearance.
    private func render(_ name: String, model: Bool, metrics: Bool, tab: ViewerTab, detent: PanelDetent,
                        unit: String = "mm", box: Bool = true, measurements: Bool = false,
                        pressLabel: String? = nil, loupeLabel: String? = nil, modelFile: URL? = nil,
                        mode: MeasureMode = .points, picks: [SIMD3<Float>] = []) async throws {
        for (suffix, style) in [("light", UIUserInterfaceStyle.light), ("dark", .dark)] {
            try await render(name + "-" + suffix, style: style, model: model, metrics: metrics, tab: tab,
                             detent: detent, unit: unit, box: box, measurements: measurements, pressLabel: pressLabel,
                             loupeLabel: loupeLabel, modelFile: modelFile, mode: mode, picks: picks)
        }
    }

    private func render(_ name: String, style: UIUserInterfaceStyle, model: Bool, metrics: Bool, tab: ViewerTab,
                        detent: PanelDetent, unit: String, box: Bool, measurements: Bool,
                        pressLabel: String?, loupeLabel: String?, modelFile: URL?, mode: MeasureMode,
                        picks: [SIMD3<Float>]) async throws {
        UserDefaults.standard.set(unit, forKey: "lengthUnit")
        UserDefaults.standard.set(box, forKey: "showBoundingBox")
        // Optional theme for a snapshot run (TEST_RUNNER_SNUG_THEME = AppTheme raw value).
        if let theme = ProcessInfo.processInfo.environment["SNUG_THEME"] {
            UserDefaults.standard.set(theme, forKey: Theme.storageKey)
        }
        let (store, scan) = try seed(model: model, withMetrics: metrics, measurements: measurements, modelFile: modelFile)
        let view = NavigationStack {
            ScanViewerScreen(scan: scan, tab: tab, detent: detent, mode: mode)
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
        // drawHierarchy does not capture RealityKit's Metal content. Two files are written per capture:
        // "<name>.png" is the hierarchy (panel, labels, toolbar; viewer area empty) and
        // "<name>-model.png" adds ARView.snapshot over the viewer area (model, box, markers; labels covered).
        func capture(_ file: String) async throws {
            let img = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            if let arView = Self.find(ViewerARView.self, in: window) {
                let shot: UIImage? = await withCheckedContinuation { c in
                    arView.snapshot(saveToHDR: false) { c.resume(returning: $0) }
                }
                let frame = arView.convert(arView.bounds, to: window)
                var loupeShot: UIImage?
                var loupeFrame = CGRect.zero
                if let loupe = arView.owner?.loupe, !loupe.isHidden {
                    loupeShot = await withCheckedContinuation { c in
                        loupe.renderView.snapshot(saveToHDR: false) { c.resume(returning: $0) }
                    }
                    loupeFrame = loupe.convert(loupe.bounds, to: window)
                }
                let combined = UIGraphicsImageRenderer(bounds: window.bounds).image { ctx in
                    img.draw(in: window.bounds)
                    shot?.draw(in: frame)
                    if let loupeShot {
                        ctx.cgContext.saveGState()
                        UIBezierPath(ovalIn: loupeFrame).addClip()
                        loupeShot.draw(in: loupeFrame)
                        ctx.cgContext.restoreGState()
                        UIColor(Theme.Colors.separator).resolvedColor(with: window.traitCollection).setStroke()
                        let rim = UIBezierPath(ovalIn: loupeFrame)
                        rim.lineWidth = 1
                        rim.stroke()
                        // Crosshair as drawn by the loupe layers: contrast underlay, then the colour.
                        let c = CGPoint(x: loupeFrame.midX, y: loupeFrame.midY)
                        for (width, colour) in [(CGFloat(4), UIColor.black), (2, UIColor.systemPink)] {
                            let cross = UIBezierPath()
                            for (dx, dy) in [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0)] {
                                cross.move(to: CGPoint(x: c.x + dx * 5, y: c.y + dy * 5))
                                cross.addLine(to: CGPoint(x: c.x + dx * 20, y: c.y + dy * 20))
                            }
                            cross.lineWidth = width
                            cross.lineCapStyle = .round
                            colour.setStroke()
                            cross.stroke()
                        }
                    }
                }
                try combined.pngData()?.write(to: URL(fileURLWithPath: dir).appending(path: "\(file)-model.png"))
            }
            try img.pngData()?.write(to: URL(fileURLWithPath: dir).appending(path: "\(file).png"))
        }

        if !picks.isEmpty, let viewer = Self.find(ViewerARView.self, in: window)?.owner {
            // Taps on faces, through the viewer's pick callback (world metres), one capture after each.
            for (i, p) in picks.enumerated() {
                viewer.onPick?(p)
                try await Task.sleep(for: .seconds(2.5))
                try await capture(name + "-pick\(i + 1)")
            }
        } else if let label = loupeLabel, let viewer = Self.find(ViewerARView.self, in: window)?.owner {
            // Loupe at a point on the model (an end point of the named measurement, projected).
            let saved = try MeasurementFile.load(from: scan.measurementsURL)
            let m = try XCTUnwrap(saved.first { $0.label == label })
            let target = try XCTUnwrap(viewer.project([m.pointA]).compactMap { $0 }.first)
            viewer.beginPlacementPreview(at: target)
            try await Task.sleep(for: .seconds(1.5))
            try await capture(name + "-loupe")
            // CPU cost of a drag update (hit test, loupe camera, marker redraw), 200 moves.
            let start = CFAbsoluteTimeGetCurrent()
            for i in 0..<200 { viewer.movePlacementPreview(to: CGPoint(x: target.x + CGFloat(i % 40), y: target.y + CGFloat(i % 25))) }
            let ms = (CFAbsoluteTimeGetCurrent() - start) * 1000 / 200
            print("LOUPE-UPDATE-MS \(ms)")
            let full = CFAbsoluteTimeGetCurrent()
            for _ in 0..<50 { viewer.showMarkers(measurements: saved, pending: nil, selected: saved.first?.id) }
            print("MARKER-REDRAW-MS \((CFAbsoluteTimeGetCurrent() - full) * 1000 / 50)")
            viewer.endPlacementPreview()
        } else if let label = pressLabel, let viewer = Self.find(ViewerARView.self, in: window)?.owner {
            // Press and hold on the middle of the named measurement: selects it and asks to delete.
            let saved = try MeasurementFile.load(from: scan.measurementsURL)
            let m = try XCTUnwrap(saved.first { $0.label == label })
            let mid = viewer.project([(m.pointA + m.pointB) / 2]).compactMap { $0 }.first
            viewer.onLongPress?(try XCTUnwrap(mid))
            try await Task.sleep(for: .seconds(1))
            try await capture(name + "-alert")
            host.presentedViewController?.dismiss(animated: false)
            try await Task.sleep(for: .seconds(1))
            try await capture(name + "-selected")
        } else {
            try await capture(name)
        }
    }

    func testSizeHalf() async throws { try await render("size-half", model: true, metrics: true, tab: .size, detent: .half) }
    func testSizeCollapsed() async throws { try await render("size-collapsed", model: true, metrics: true, tab: .size, detent: .collapsed) }
    func testSizeInch() async throws { try await render("size-inch", model: true, metrics: true, tab: .size, detent: .half, unit: "in") }
    func testSizeNoMetricsNoBox() async throws { try await render("size-nometrics-nobox", model: true, metrics: false, tab: .size, detent: .half, box: false) }
    func testMeasurementsTall() async throws { try await render("measurements-tall", model: true, metrics: true, tab: .measurements, detent: .tall) }
    func testExportHalf() async throws { try await render("export-half", model: true, metrics: true, tab: .export, detent: .half) }
    func testNotesHalf() async throws { try await render("notes-half", model: true, metrics: true, tab: .notes, detent: .half) }
    func testMarkers() async throws {
        try await render("markers", model: true, metrics: true, tab: .measurements, detent: .half,
                         measurements: true, pressLabel: "M2")
    }
    func testLoupe() async throws {
        try await render("loupe", model: true, metrics: true, tab: .measurements, detent: .half,
                         measurements: true, loupeLabel: "M3")
    }
    /// Notes tab on the step fixture: two taps place a pin, captured after each.
    func testNotesPins() async throws {
        let url = try MeasureFaceFixtures.writeUSDZ(MeasureFaceFixtures.stepMesh())
        try await render("notes-pins", model: true, metrics: false, tab: .notes, detent: .half,
                         modelFile: url, picks: [[0.015, 0.02, 0.03], [0.05, 0.07, 0.03]])
    }
    func testFaces() async throws {
        let url = try MeasureFaceFixtures.writeUSDZ(MeasureFaceFixtures.stepMesh())
        // Plate top (y = 0.02) and block top (y = 0.07), both visible from the default camera.
        try await render("faces", model: true, metrics: false, tab: .measurements, detent: .half,
                         modelFile: url, mode: .faces, picks: [[0.015, 0.02, 0.03], [0.05, 0.07, 0.03]])
    }
    func testFacesRows() async throws {
        let url = try MeasureFaceFixtures.writeUSDZ(MeasureFaceFixtures.stepMesh())
        try await render("faces-rows", model: true, metrics: false, tab: .measurements, detent: .tall,
                         modelFile: url, mode: .faces, picks: [[0.015, 0.02, 0.03], [0.05, 0.07, 0.03]])
    }
    func testNoModel() async throws { try await render("nomodel", model: false, metrics: false, tab: .size, detent: .half) }
}
