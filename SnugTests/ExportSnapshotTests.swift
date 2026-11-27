import XCTest
import SwiftUI
@testable import Snug

/// Hosts the Export tab in a window and writes PNGs when SNUG_SNAPSHOT_DIR is set.
/// Needs SNUG_EXPORT_MODEL (a small USDZ); skipped otherwise.
@MainActor
final class ExportSnapshotTests: XCTestCase {
    nonisolated(unsafe) static var keep: [UIWindow] = []

    private func seed(prepareMesh: Bool) async throws -> Scan {
        guard let path = ProcessInfo.processInfo.environment["SNUG_EXPORT_MODEL"],
              FileManager.default.fileExists(atPath: path) else { throw XCTSkip("SNUG_EXPORT_MODEL not set") }
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appending(path: "ExportSnap-\(UUID().uuidString)")
        let folder = root.appending(path: "2026-11-20_101500_object")
        try fm.createDirectory(at: folder.appending(path: "Images"), withIntermediateDirectories: true)
        for i in 1...6 { try Data(repeating: UInt8(i), count: 4000).write(to: folder.appending(path: "Images/\(i).jpg")) }
        try fm.copyItem(at: URL(filePath: path), to: folder.appending(path: "model.usdz"))
        let scan = try XCTUnwrap(Scan(folder: folder))
        if prepareMesh {
            let mpu = try await MeshExporter.metersPerUnit(of: scan.modelURL)
            _ = try MeshExporter.exportMesh(source: scan.modelURL, name: scan.name,
                                            directory: scan.exportFolder, metersPerUnit: mpu)
        }
        return scan
    }

    private func snapshot<V: View>(_ name: String, _ content: () -> V) async throws {
        for (suffix, style) in [("light", UIUserInterfaceStyle.light), ("dark", .dark)] {
            let host = UIHostingController(rootView: content())
            let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(x: 0, y: 0, width: 402, height: 500)
            window.overrideUserInterfaceStyle = style
            window.rootViewController = host
            window.makeKeyAndVisible()
            Self.keep.append(window)
            try await Task.sleep(for: .seconds(1.5))
            guard let dir = ProcessInfo.processInfo.environment["SNUG_SNAPSHOT_DIR"] else { continue }
            let img = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            try img.pngData()?.write(to: URL(fileURLWithPath: dir).appending(path: "\(name)-\(suffix).png"))
        }
    }

    /// The panel surface the tab sits on in the viewer.
    private func panel<V: View>(_ content: V) -> some View {
        content.background(Theme.Colors.surface)
    }

    func testUnprepared() async throws {
        let scan = try await seed(prepareMesh: false)
        try await snapshot("export-unprepared") { panel(ExportView(scan: scan, embedded: true)) }
    }

    func testMeshPrepared() async throws {
        let scan = try await seed(prepareMesh: true)
        try await snapshot("export-mesh-prepared") { panel(ExportView(scan: scan, embedded: true)) }
    }

    func testStandalone() async throws {
        let scan = try await seed(prepareMesh: false)
        try await snapshot("export-standalone") { NavigationStack { ExportView(scan: scan) } }
    }

    /// The zip row while it prepares, and a failed row. The view's own state cannot be driven from here,
    /// so the rows are built from the same logic and drawn with the same row view.
    func testPreparingAndFailed() async throws {
        var state = ExportState()
        state.preparing = [.images]
        state.mesh = PreparedMesh(url: URL(filePath: "/x.stl"), isSTL: true, sizeMM: [100, 100, 100], bytes: 684)
        state.usdzBytes = 565
        state.errors[.mesh] = "Mesh export failed: no file was written"
        let rows = ExportLogic.rows(hasModel: true, imageCount: 6, state: state)
        try await snapshot("export-preparing") {
            panel(List {
                ForEach(rows) { row in
                    ExportRowView(row: row) {}
                        .listRowBackground(Theme.Colors.surface)
                        .listRowSeparatorTint(Theme.Colors.separator)
                }
            }.scrollContentBackground(.hidden))
        }
    }
}
