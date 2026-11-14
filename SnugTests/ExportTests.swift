import XCTest
import ModelIO
@testable import Snug

final class ExportTests: XCTestCase {
    private var tmp: URL!

    override func setUpWithError() throws {
        tmp = FileManager.default.temporaryDirectory.appending(path: "ExportTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: tmp) }

    /// 0.01 m box written to USDC (ModelIO cannot write USDZ), nested under a translated node.
    private func makeBox() throws -> URL {
        let box = MDLMesh(boxWithExtent: [0.01, 0.02, 0.03], segments: [1, 1, 1],
                          inwardNormals: false, geometryType: .triangles, allocator: nil)
        box.transform = MDLTransform(matrix: simd_float4x4(translation: [1, 0, 0]))
        let asset = MDLAsset()
        asset.add(box)
        let url = tmp.appending(path: "box.usdc")
        try asset.export(to: url)
        return url
    }

    private func bounds(_ url: URL) -> SIMD3<Float> {
        let a = MDLAsset(url: url)
        let b = a.boundingBox
        return b.maxBounds - b.minBounds
    }

    private func check(forceOBJ: Bool) throws {
        let src = try makeBox()
        let r = try MeshExporter.exportMesh(
            source: src, name: "t", directory: tmp.appending(path: "out"), metersPerUnit: 1, forceOBJ: forceOBJ)
        XCTAssertEqual(r.url.pathExtension, forceOBJ || !MeshExporter.canExportSTL ? "obj" : "stl")
        XCTAssertEqual(r.sizeMM.x, 10, accuracy: 0.01)
        XCTAssertEqual(r.sizeMM.y, 20, accuracy: 0.01)
        XCTAssertEqual(r.sizeMM.z, 30, accuracy: 0.01)
        let reread = bounds(r.url)
        XCTAssertEqual(reread.x, 10, accuracy: 0.05)
        XCTAssertEqual(reread.y, 20, accuracy: 0.05)
        XCTAssertEqual(reread.z, 30, accuracy: 0.05)
    }

    func testSTLCapabilityReported() {
        print("canExport stl=\(MDLAsset.canExportFileExtension("stl")) usdz=\(MDLAsset.canExportFileExtension("usdz")) usdc=\(MDLAsset.canExportFileExtension("usdc")) obj=\(MDLAsset.canExportFileExtension("obj"))")
    }

    func testMeshBoundsAreMillimetres() throws { try check(forceOBJ: false) }
    func testOBJFallbackBoundsAreMillimetres() throws { try check(forceOBJ: true) }

    func testNodeTransformIsBaked() throws {
        let src = try makeBox()
        let r = try MeshExporter.exportMesh(
            source: src, name: "t", directory: tmp.appending(path: "out"), metersPerUnit: 1, forceOBJ: true)
        let b = MDLAsset(url: r.url).boundingBox
        // Box centre was translated to x = 1 m -> 1000 mm.
        XCTAssertEqual((b.minBounds.x + b.maxBounds.x) / 2, 1000, accuracy: 0.1)
    }

    /// A 10-unit cube in a metersPerUnit = 0.01 file is 100 mm. ModelIO reads raw
    /// units (10), so the exporter must take the factor from RealityKit.
    @MainActor
    func testCentimetreFileExportsAsMillimetres() async throws {
        let src = try UnitFixture.cube(metersPerUnit: 0.01, size: 10)
        let mpu = try await MeshExporter.metersPerUnit(of: src)
        XCTAssertEqual(mpu, 0.01, accuracy: 1e-6)
        let r = try MeshExporter.exportMesh(
            source: src, name: "cm", directory: tmp.appending(path: "out"), metersPerUnit: mpu)
        XCTAssertEqual(r.sizeMM.x, 100, accuracy: 0.01)
        let reread = bounds(r.url)
        XCTAssertEqual(reread.z, 100, accuracy: 0.05)
    }

    func testZip() throws {
        let folder = tmp.appending(path: "Images")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("a".utf8).write(to: folder.appending(path: "a.txt"))
        try Data("b".utf8).write(to: folder.appending(path: "b.txt"))
        let zip = try MeshExporter.zipFolder(folder, name: "scan", directory: tmp.appending(path: "out"))
        XCTAssertEqual(zip.lastPathComponent, "scan_Images.zip")
        let data = try Data(contentsOf: zip)
        XCTAssertFalse(data.isEmpty)
        XCTAssertEqual(Array(data.prefix(2)), Array("PK".utf8))
        // Overwrite works.
        _ = try MeshExporter.zipFolder(folder, name: "scan", directory: tmp.appending(path: "out"))
    }
}

private extension simd_float4x4 {
    init(translation t: SIMD3<Float>) {
        self = matrix_identity_float4x4
        columns.3 = SIMD4(t, 1)
    }
}
