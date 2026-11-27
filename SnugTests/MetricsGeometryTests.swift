import XCTest
import simd
@testable import Snug

/// Known-answer tests for MeshGeometry. Tolerance 1e-12 on Double arithmetic
/// with small integers (results are exact up to rounding of a few operations).
final class MetricsGeometryTests: XCTestCase {
    private let eps = 1e-12

    /// Unit-cube faces, each a quad wound counter-clockwise seen from outside.
    static let cubeFaces: [[SIMD3<Double>]] = [
        [[0, 0, 0], [0, 0, 1], [0, 1, 1], [0, 1, 0]], // -X
        [[1, 0, 0], [1, 1, 0], [1, 1, 1], [1, 0, 1]], // +X
        [[0, 0, 0], [1, 0, 0], [1, 0, 1], [0, 0, 1]], // -Y
        [[0, 1, 0], [0, 1, 1], [1, 1, 1], [1, 1, 0]], // +Y
        [[0, 0, 0], [0, 1, 0], [1, 1, 0], [1, 0, 0]], // -Z
        [[0, 0, 1], [1, 0, 1], [1, 1, 1], [0, 1, 1]], // +Z
    ]

    /// Box from quads. `shared`: 8 shared vertices. Otherwise 4 vertices per face
    /// (24 in total), as a photogrammetry mesh duplicates vertices at UV seams.
    static func box(size: SIMD3<Double> = [1, 1, 1], offset: SIMD3<Double> = .zero,
                    shared: Bool = true, skipFace: Int? = nil, jitter: Double = 0) -> TriangleMesh {
        var mesh = TriangleMesh()
        var lookup: [SIMD3<Double>: UInt32] = [:]
        for (f, face) in cubeFaces.enumerated() where f != skipFace {
            let ids: [UInt32] = face.enumerated().map { (k, unit) in
                var p = unit * size + offset
                if shared, let id = lookup[p] { return id }
                if !shared { p.x += jitter * Double(k % 2) }
                mesh.positions.append(p)
                let id = UInt32(mesh.positions.count - 1)
                if shared { lookup[p] = id }
                return id
            }
            mesh.triangles.append([ids[0], ids[1], ids[2]])
            mesh.triangles.append([ids[0], ids[2], ids[3]])
        }
        return mesh
    }

    static func inverted(_ m: TriangleMesh) -> TriangleMesh {
        TriangleMesh(positions: m.positions, triangles: m.triangles.map { SIMD3($0.x, $0.z, $0.y) })
    }

    func testUnitCube() throws {
        let cube = Self.box()
        XCTAssertEqual(cube.triangles.count, 12)
        XCTAssertEqual(cube.positions.count, 8)
        let b = try XCTUnwrap(MeshGeometry.bounds(cube))
        XCTAssertEqual(b.size, [1, 1, 1])
        XCTAssertEqual(MeshGeometry.surfaceArea(cube), 6, accuracy: eps)
        XCTAssertTrue(MeshGeometry.isClosed(cube))
        XCTAssertEqual(MeshGeometry.signedVolume(cube), 1, accuracy: eps)
        XCTAssertEqual(try XCTUnwrap(MeshGeometry.volume(cube)), 1, accuracy: eps)
    }

    func testSeamDuplicatedVerticesStillClosed() throws {
        let cube = Self.box(shared: false)
        XCTAssertEqual(cube.positions.count, 24)
        XCTAssertTrue(MeshGeometry.isClosed(cube))
        XCTAssertEqual(try XCTUnwrap(MeshGeometry.volume(cube)), 1, accuracy: eps)
        XCTAssertEqual(MeshGeometry.surfaceArea(cube), 6, accuracy: eps)
    }

    /// Weld tolerance is 1e-6 x diagonal = 1.732e-6 for the unit cube.
    func testWeldToleranceBoundary() {
        XCTAssertEqual(MeshGeometry.weldTolerance(Self.box()), 3.0.squareRoot() * 1e-6, accuracy: 1e-15)
        // Seam copies displaced by 1e-9 weld; by 1e-4 they leave a gap.
        XCTAssertTrue(MeshGeometry.isClosed(Self.box(shared: false, jitter: 1e-9)))
        XCTAssertFalse(MeshGeometry.isClosed(Self.box(shared: false, jitter: 1e-4)))
        XCTAssertNil(MeshGeometry.volume(Self.box(shared: false, jitter: 1e-4)))
    }

    /// Points within tolerance but in neighbouring grid cells must still weld.
    func testWeldAcrossCellBoundary() {
        let t = 1.0
        let map = MeshGeometry.weld([[0.999, 0, 0], [1.001, 0, 0], [3, 0, 0]], tolerance: t)
        XCTAssertEqual(map, [0, 0, 2])
    }

    func testOpenCubeHasAreaButNoVolume() throws {
        let open = Self.box(skipFace: 5)
        XCTAssertEqual(open.triangles.count, 10)
        XCTAssertFalse(MeshGeometry.isClosed(open))
        XCTAssertNil(MeshGeometry.volume(open))
        XCTAssertEqual(MeshGeometry.surfaceArea(open), 5, accuracy: eps)
        XCTAssertEqual(try XCTUnwrap(MeshGeometry.bounds(open)).size, [1, 1, 1])
    }

    func testScaledTranslatedBox() throws {
        let box = Self.box(size: [2, 3, 4], offset: [10, -5, 7])
        let b = try XCTUnwrap(MeshGeometry.bounds(box))
        XCTAssertEqual(b.min, [10, -5, 7])
        XCTAssertEqual(b.size, [2, 3, 4])
        XCTAssertEqual(MeshGeometry.surfaceArea(box), 2 * (6 + 8 + 12), accuracy: eps)
        XCTAssertEqual(try XCTUnwrap(MeshGeometry.volume(box)), 24, accuracy: eps)
    }

    func testTetrahedron() throws {
        let tet = TriangleMesh(positions: [[0, 0, 0], [1, 0, 0], [0, 1, 0], [0, 0, 1]],
                               triangles: [[0, 2, 1], [0, 1, 3], [0, 3, 2], [1, 2, 3]])
        XCTAssertTrue(MeshGeometry.isClosed(tet))
        XCTAssertEqual(MeshGeometry.signedVolume(tet), 1.0 / 6, accuracy: eps)
        XCTAssertEqual(MeshGeometry.surfaceArea(tet), 1.5 + 3.0.squareRoot() / 2, accuracy: eps)
    }

    /// Inward winding: signed volume is negative, reported volume is the same positive value.
    func testInvertedWinding() throws {
        let inv = Self.inverted(Self.box(size: [2, 3, 4]))
        XCTAssertTrue(MeshGeometry.isClosed(inv))
        XCTAssertEqual(MeshGeometry.signedVolume(inv), -24, accuracy: eps)
        XCTAssertEqual(try XCTUnwrap(MeshGeometry.volume(inv)), 24, accuracy: eps)
    }

    /// One face flipped: every edge is used twice, but two edges run the same way.
    func testInconsistentOrientationIsNotClosed() {
        var cube = Self.box()
        cube.triangles[0] = SIMD3(cube.triangles[0].x, cube.triangles[0].z, cube.triangles[0].y)
        cube.triangles[1] = SIMD3(cube.triangles[1].x, cube.triangles[1].z, cube.triangles[1].y)
        XCTAssertFalse(MeshGeometry.isClosed(cube))
        XCTAssertNil(MeshGeometry.volume(cube))
    }

    /// A third triangle on an existing edge makes it non-manifold.
    func testNonManifoldEdgeIsNotClosed() {
        var cube = Self.box()
        cube.positions.append([0.5, 2, 0.5])
        let extra = UInt32(cube.positions.count - 1)
        cube.triangles.append([cube.triangles[0].x, cube.triangles[0].y, extra])
        XCTAssertFalse(MeshGeometry.isClosed(cube))
    }

    func testEmptyMesh() {
        XCTAssertNil(MeshGeometry.bounds(TriangleMesh()))
        XCTAssertFalse(MeshGeometry.isClosed(TriangleMesh()))
        XCTAssertNil(MeshGeometry.metrics(metres: TriangleMesh()))
    }

    /// 0.1 m cube: 100 mm sides, 0.06 m2 = 600 cm2, 0.001 m3 = 1000 cm3.
    func testMetricsUnits() throws {
        let m = try XCTUnwrap(MeshGeometry.metrics(metres: Self.box(size: [0.1, 0.2, 0.05])))
        XCTAssertEqual(m.widthMM, 100, accuracy: 1e-9)
        XCTAssertEqual(m.heightMM, 200, accuracy: 1e-9)
        XCTAssertEqual(m.depthMM, 50, accuracy: 1e-9)
        // 2 x (0.1*0.2 + 0.1*0.05 + 0.2*0.05) = 0.07 m2 = 700 cm2
        XCTAssertEqual(m.surfaceCM2, 700, accuracy: 1e-9)
        // 0.1*0.2*0.05 = 0.001 m3 = 1000 cm3
        XCTAssertEqual(try XCTUnwrap(m.volumeCM3), 1000, accuracy: 1e-9)
        XCTAssertEqual(m.triangles, 12)

        let open = try XCTUnwrap(MeshGeometry.metrics(metres: Self.box(size: [0.1, 0.1, 0.1], skipFace: 0)))
        XCTAssertNil(open.volumeCM3)
        XCTAssertEqual(open.surfaceCM2, 500, accuracy: 1e-9)
    }
}
