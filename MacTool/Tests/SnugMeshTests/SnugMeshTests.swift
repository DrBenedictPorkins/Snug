import XCTest
import ModelIO
@testable import SnugMesh

final class SnugMeshTests: XCTestCase {
    func testBoxExportBoundsAre10mm() throws {
        let mesh = MDLMesh.newBox(withDimensions: SIMD3<Float>(repeating: 0.01), segments: SIMD3<UInt32>(1, 1, 1),
                                  geometryType: .triangles, inwardNormals: false, allocator: nil)
        let asset = MDLAsset()
        asset.add(mesh)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("snugmesh-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let result = try MeshExport.exportMillimetres(asset: asset, destination: dir.appendingPathComponent("box.stl"))
        XCTAssertEqual(result.format, "stl")
        XCTAssertFalse(result.usedFallback)
        XCTAssertEqual(result.bounds.size.x, 10.0, accuracy: 0.01)

        let reread = MDLAsset(url: result.url)
        let b = try XCTUnwrap(MeshExport.bounds(of: reread))
        XCTAssertEqual(b.size.x, 10.0, accuracy: 0.01)
        XCTAssertEqual(b.size.y, 10.0, accuracy: 0.01)
        XCTAssertEqual(b.size.z, 10.0, accuracy: 0.01)
        XCTAssertEqual(b.summary, "10.0 x 10.0 x 10.0 mm")
    }

    func testNodeTransformIsBaked() throws {
        let mesh = MDLMesh.newBox(withDimensions: SIMD3<Float>(0.01, 0.02, 0.03), segments: SIMD3<UInt32>(1, 1, 1),
                                  geometryType: .triangles, inwardNormals: false, allocator: nil)
        let parent = MDLObject()
        var m = matrix_identity_float4x4
        m.columns.3 = SIMD4<Float>(1, 0, 0, 1)   // translate 1 m in x
        parent.transform = MDLTransform(matrix: m)
        parent.addChild(mesh)
        let asset = MDLAsset()
        asset.add(parent)

        let baked = try MeshExport.bakedAsset(from: asset, scale: 1000)
        let b = try XCTUnwrap(MeshExport.bounds(of: baked))
        XCTAssertEqual(b.min.x, 1000 - 5, accuracy: 0.01)
        XCTAssertEqual(b.size.y, 20.0, accuracy: 0.01)
        XCTAssertEqual(b.size.z, 30.0, accuracy: 0.01)
    }

    /// 10-unit cube in a metersPerUnit = 0.01 file must export as 100 mm.
    @MainActor
    func testCentimetreFileExportsAsMillimetres() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let src = dir.appendingPathComponent("cube.usda")
        let pts = "(0,0,0),(0,0,10),(0,10,0),(0,10,10),(10,0,0),(10,0,10),(10,10,0),(10,10,10)"
        try """
        #usda 1.0
        (
            defaultPrim = "Root"
            metersPerUnit = 0.01
            upAxis = "Y"
        )
        def Xform "Root"
        {
            def Mesh "Cube"
            {
                int[] faceVertexCounts = [4, 4, 4, 4, 4, 4]
                int[] faceVertexIndices = [0,1,3,2, 2,3,7,6, 6,7,5,4, 4,5,1,0, 2,6,4,0, 7,3,1,5]
                point3f[] points = [\(pts)]
            }
        }
        """.write(to: src, atomically: true, encoding: .utf8)
        let mpu = try await MeshExport.metersPerUnit(of: src)
        XCTAssertEqual(mpu, 0.01, accuracy: 1e-6)
        let result = try MeshExport.exportMillimetres(
            asset: MDLAsset(url: src), destination: dir.appendingPathComponent("cube.stl"), scale: 1000 * mpu)
        XCTAssertEqual(result.bounds.max.x - result.bounds.min.x, 100, accuracy: 0.01)
    }

    func testParseDefaults() throws {
        let o = try parseArguments(["scan.zip", "--no-background"])
        XCTAssertEqual(o.input, "scan.zip")
        XCTAssertEqual(o.detail, .full)
        XCTAssertNil(o.outputDirectory)
        XCTAssertEqual(o.ordering, .unordered)
        XCTAssertEqual(o.sensitivity, .high)
        XCTAssertFalse(o.keepSurroundings)
    }

    func testParseKeepSurroundings() throws {
        let o = try parseArguments(["scan.zip", "--keep-surroundings"])
        XCTAssertTrue(o.keepSurroundings)
    }

    func testParseBackgroundChoiceRequired() {
        XCTAssertThrowsError(try parseArguments(["scan.zip"])) {
            XCTAssertEqual($0 as? ParseError, .missingBackgroundChoice)
        }
        XCTAssertThrowsError(try parseArguments(["scan.zip", "--keep-surroundings", "--no-background"])) {
            XCTAssertEqual($0 as? ParseError, .conflictingBackgroundChoice)
        }
    }

    func testParseSensitivityNormal() throws {
        let o = try parseArguments(["scan.zip", "--no-background", "--sensitivity", "normal"])
        XCTAssertEqual(o.sensitivity, .normal)
    }

    func testParseAllOptions() throws {
        let o = try parseArguments(["--detail", "raw", "imgs", "--out", "/o", "--ordering", "sequential", "--sensitivity", "high", "--keep-surroundings"])
        XCTAssertEqual(o, ReconOptions(input: "imgs", detail: .raw, outputDirectory: "/o", ordering: .sequential, sensitivity: .high, keepSurroundings: true))
    }

    func testParseErrors() {
        XCTAssertThrowsError(try parseArguments([])) { XCTAssertEqual($0 as? ParseError, .missingInput) }
        XCTAssertThrowsError(try parseArguments(["a", "--no-background", "--detail"])) { XCTAssertEqual($0 as? ParseError, .missingValue("--detail")) }
        XCTAssertThrowsError(try parseArguments(["a", "--detail", "ultra", "--no-background"])) {
            XCTAssertEqual($0 as? ParseError, .invalidValue(flag: "--detail", value: "ultra"))
        }
        XCTAssertThrowsError(try parseArguments(["a", "--bogus", "--no-background"])) { XCTAssertEqual($0 as? ParseError, .unknownOption("--bogus")) }
        XCTAssertThrowsError(try parseArguments(["a", "b", "--no-background"])) { XCTAssertEqual($0 as? ParseError, .extraArgument("b")) }
        XCTAssertThrowsError(try parseArguments(["--help"])) { XCTAssertEqual($0 as? ParseError, .helpRequested) }
    }
}
