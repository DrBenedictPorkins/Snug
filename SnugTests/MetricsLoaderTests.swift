import XCTest
import ModelIO
import simd
@testable import Snug

/// MeshLoader: files to world-space metres. Positions pass through Float32, so
/// file-based checks use 1e-6 relative tolerance; in-memory ones are exact.
final class MetricsLoaderTests: XCTestCase {
    private var tmp: URL!

    override func setUpWithError() throws {
        tmp = FileManager.default.temporaryDirectory.appending(path: "MetricsLoaderTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: tmp) }

    // MARK: Files

    /// 10-unit quad cube in a metersPerUnit = 0.01 USDA: 0.1 m, closed, 0.001 m3.
    @MainActor
    func testCentimetreQuadCubeUSDA() async throws {
        let url = try UnitFixture.cube(metersPerUnit: 0.01, size: 10)
        let mpu = Double(try await MeshExporter.metersPerUnit(of: url))
        XCTAssertEqual(mpu, 0.01, accuracy: 1e-9)
        let mesh = try MeshLoader.load(url: url, metersPerUnit: mpu)
        let m = try XCTUnwrap(MeshGeometry.metrics(metres: mesh))
        XCTAssertEqual(m.widthMM, 100, accuracy: 1e-3)
        XCTAssertEqual(m.heightMM, 100, accuracy: 1e-3)
        XCTAssertEqual(m.depthMM, 100, accuracy: 1e-3)
        XCTAssertEqual(m.surfaceCM2, 600, accuracy: 1e-3)
        XCTAssertEqual(try XCTUnwrap(m.volumeCM3), 1000, accuracy: 1e-3)
        XCTAssertEqual(m.triangles, 12)
    }

    func testNestedTransformsApplied() throws {
        let url = try MetricsFixtures.nestedTetrahedronUSDA(in: tmp)
        let mesh = try MeshLoader.load(url: url, metersPerUnit: 1)
        let b = try XCTUnwrap(MeshGeometry.bounds(mesh))
        for k in 0..<3 {
            XCTAssertEqual(b.min[k], [2, 2, 3][k], accuracy: 1e-6)
            XCTAssertEqual(b.max[k], [4, 4, 5][k], accuracy: 1e-6)
        }
        XCTAssertEqual(mesh.triangles.count, 4)
        XCTAssertEqual(try XCTUnwrap(MeshGeometry.volume(mesh)), 8.0 / 6, accuracy: 1e-5)
    }

    /// The centimetre cube packed into a USDZ package: still 0.1 m.
    @MainActor
    func testPackedUSDZ() async throws {
        let src = try UnitFixture.cube(metersPerUnit: 0.01, size: 10)
        let usdz = tmp.appending(path: "model.usdz")
        try MetricsFixtures.writeUSDZ(from: src, to: usdz)
        let mpu = Double(try await MeshExporter.metersPerUnit(of: usdz))
        let mesh = try MeshLoader.load(url: usdz, metersPerUnit: mpu)
        let size = try XCTUnwrap(MeshGeometry.bounds(mesh)).size
        print("USDZ: metersPerUnit=\(mpu) size=\(size) triangles=\(mesh.triangles.count) closed=\(MeshGeometry.isClosed(mesh))")
        for k in 0..<3 { XCTAssertEqual(size[k], 0.1, accuracy: 1e-6) }
        XCTAssertEqual(MeshGeometry.surfaceArea(mesh), 0.06, accuracy: 1e-7)
    }

    func testMissingFileThrowsNoMesh() {
        XCTAssertThrowsError(try MeshLoader.load(url: tmp.appending(path: "none.usdz"), metersPerUnit: 1)) {
            XCTAssertEqual($0 as? MeshLoadError, .noMesh)
        }
    }

    // MARK: Index types and topology (in memory)

    func testUInt8Triangles() throws {
        let m = MetricsFixtures.mesh(positions: [[0, 0, 0], [1, 0, 0], [0, 1, 0], [0, 0, 1]],
                                     indices: [0, 2, 1, 0, 1, 3, 0, 3, 2, 1, 2, 3],
                                     indexType: .uInt8, geometry: .triangles)
        let t = try MeshLoader.triangles(of: m, world: matrix_identity_float4x4)
        XCTAssertEqual(t.triangles, [[0, 2, 1], [0, 1, 3], [0, 3, 2], [1, 2, 3]])
        XCTAssertEqual(try XCTUnwrap(MeshGeometry.volume(t)), 1.0 / 6, accuracy: 1e-12)
    }

    func testUInt16QuadsAreSplit() throws {
        let m = MetricsFixtures.mesh(positions: MetricsFixtures.unitCubeCorners, indices: MetricsFixtures.unitCubeQuads,
                                     indexType: .uInt16, geometry: .quads)
        let t = try MeshLoader.triangles(of: m, world: matrix_identity_float4x4)
        XCTAssertEqual(t.triangles.count, 12)
        XCTAssertEqual(MeshGeometry.surfaceArea(t), 6, accuracy: 1e-12)
        XCTAssertEqual(MeshGeometry.signedVolume(t), 1, accuracy: 1e-12)
    }

    func testUInt32VariableTopologyFan() throws {
        // Same cube as six 4-corner faces in a variable-topology submesh.
        let m = MetricsFixtures.mesh(positions: MetricsFixtures.unitCubeCorners, indices: MetricsFixtures.unitCubeQuads,
                                     indexType: .uInt32, geometry: .variableTopology,
                                     faceCounts: [4, 4, 4, 4, 4, 4])
        let t = try MeshLoader.triangles(of: m, world: matrix_identity_float4x4)
        XCTAssertEqual(t.triangles.count, 12)
        XCTAssertEqual(MeshGeometry.signedVolume(t), 1, accuracy: 1e-12)
    }

    /// Strip 0,1,2,3 over a unit square: triangles (0,1,2) and (2,1,3) with the same facing.
    func testTriangleStripAlternatesWinding() throws {
        let m = MetricsFixtures.mesh(positions: [[0, 0, 0], [1, 0, 0], [0, 1, 0], [1, 1, 0]],
                                     indices: [0, 1, 2, 3], indexType: .uInt32, geometry: .triangleStrips)
        let t = try MeshLoader.triangles(of: m, world: matrix_identity_float4x4)
        XCTAssertEqual(t.triangles, [[0, 1, 2], [2, 1, 3]])
        XCTAssertEqual(MeshGeometry.surfaceArea(t), 1, accuracy: 1e-12)
        func normalZ(_ tri: SIMD3<UInt32>) -> Double {
            let a = t.positions[Int(tri.x)], b = t.positions[Int(tri.y)], c = t.positions[Int(tri.z)]
            return simd_cross(b - a, c - a).z
        }
        XCTAssertGreaterThan(normalZ(t.triangles[0]), 0)
        XCTAssertGreaterThan(normalZ(t.triangles[1]), 0)
    }

    func testWorldTransformApplied() throws {
        var world = matrix_identity_float4x4
        world.columns.0.x = 2; world.columns.3 = [10, 0, 0, 1]
        let m = MetricsFixtures.mesh(positions: [[0, 0, 0], [1, 0, 0], [0, 1, 0]], indices: [0, 1, 2],
                                     indexType: .uInt16, geometry: .triangles)
        let t = try MeshLoader.triangles(of: m, world: world)
        XCTAssertEqual(t.positions, [[10, 0, 0], [12, 0, 0], [10, 1, 0]])
    }

    func testLinesAreRejected() {
        let m = MetricsFixtures.mesh(positions: [[0, 0, 0], [1, 0, 0]], indices: [0, 1],
                                     indexType: .uInt16, geometry: .lines)
        XCTAssertThrowsError(try MeshLoader.triangles(of: m, world: matrix_identity_float4x4)) {
            XCTAssertEqual($0 as? MeshLoadError, .unsupportedTopology("lines"))
        }
    }

    func testIndexOutOfRangeIsRejected() {
        let m = MetricsFixtures.mesh(positions: [[0, 0, 0], [1, 0, 0], [0, 1, 0]], indices: [0, 1, 7],
                                     indexType: .uInt16, geometry: .triangles)
        XCTAssertThrowsError(try MeshLoader.triangles(of: m, world: matrix_identity_float4x4)) {
            XCTAssertEqual($0 as? MeshLoadError, .indexOutOfRange)
        }
    }

    // MARK: Real scan (local only)

    /// Set TEST_RUNNER_SNUG_REAL_MODEL to a USDZ path to run; skipped otherwise.
    @MainActor
    func testRealModelIfProvided() async throws {
        guard let path = ProcessInfo.processInfo.environment["SNUG_REAL_MODEL"],
              FileManager.default.fileExists(atPath: path) else {
            throw XCTSkip("SNUG_REAL_MODEL not set")
        }
        let url = URL(filePath: path)
        let mpu = Double(try await MeshExporter.metersPerUnit(of: url))
        let mesh = try MeshLoader.load(url: url, metersPerUnit: mpu)
        let b = try XCTUnwrap(MeshGeometry.bounds(mesh))
        let m = try XCTUnwrap(MeshGeometry.metrics(metres: mesh))
        print("REAL MODEL mpu=\(mpu) size_m=\(b.size) triangles=\(m.triangles) vertices=\(mesh.positions.count) " +
              "surfaceCM2=\(m.surfaceCM2) volumeCM3=\(String(describing: m.volumeCM3)) " +
              "weldTol=\(MeshGeometry.weldTolerance(mesh))")
        // Closedness diagnostics: by index (no weld), exact position, and the default tolerance.
        for (label, map) in [("index", Array(0..<mesh.positions.count)),
                             ("exact", MeshGeometry.weld(mesh.positions, tolerance: 0)),
                             ("tol", MeshGeometry.weld(mesh.positions, tolerance: MeshGeometry.weldTolerance(mesh)))] {
            print("REAL MODEL edges[\(label)]: \(Self.edgeStats(mesh, map: map))")
        }
        if let out = ProcessInfo.processInfo.environment["SNUG_THUMB_OUT"] {
            try ScanThumbnail.writePNG(try ScanThumbnail.renderModel(url: url), to: URL(filePath: out))
        }
    }

    /// Welded vertex count, and how many undirected edges are used by 1, 2 (opposite),
    /// 2 (same direction) and 3+ triangles. Euler characteristic V - E + F.
    private static func edgeStats(_ mesh: TriangleMesh, map: [Int]) -> String {
        struct E: Hashable { var a: Int; var b: Int }
        var uses: [E: (f: Int, b: Int)] = [:]
        for t in mesh.triangles {
            let v = [map[Int(t.x)], map[Int(t.y)], map[Int(t.z)]]
            for k in 0..<3 {
                let a = v[k], c = v[(k + 1) % 3]
                if a < c { uses[E(a: a, b: c), default: (0, 0)].f += 1 } else { uses[E(a: c, b: a), default: (0, 0)].b += 1 }
            }
        }
        var one = 0, pairOK = 0, pairSame = 0, more = 0
        for u in uses.values {
            switch u.f + u.b {
            case 1: one += 1
            case 2: if u.f == 1 { pairOK += 1 } else { pairSame += 1 }
            default: more += 1
            }
        }
        let verts = Set(map).count
        return "V=\(verts) E=\(uses.count) F=\(mesh.triangles.count) chi=\(verts - uses.count + mesh.triangles.count) " +
               "boundary=\(one) manifoldOK=\(pairOK) sameDir=\(pairSame) nonManifold=\(more)"
    }

    func testCRC32KnownValue() {
        XCTAssertEqual(MetricsFixtures.crc32(Data("123456789".utf8)), 0xCBF4_3926)
    }
}
