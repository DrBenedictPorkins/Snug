import XCTest
import ModelIO
import RealityKit
import simd
@testable import Snug

/// MeshLoader output must be in the frame RealityKit shows (Y up), for Y-up and Z-up files.
final class MetricsUpAxisTests: XCTestCase {
    private var tmp: URL!

    override func setUpWithError() throws {
        tmp = FileManager.default.temporaryDirectory.appending(path: "MetricsUpAxisTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: tmp) }

    /// Closed box, 10 x 20 x 30 mm along the file's x, y, z, with its corner at
    /// (100, 200, 300) mm: distinct extents catch an axis swap, the off-origin corner
    /// catches a mirror. 12 triangles wound outward.
    private func box(up: String, metersPerUnit mpu: Double, ext: String) throws -> URL {
        let k = 1 / mpu
        let lo = SIMD3<Double>(0.1, 0.2, 0.3) * k, hi = SIMD3<Double>(0.11, 0.22, 0.33) * k
        let corners = (0..<8).map { i -> String in
            let p = SIMD3(i & 4 != 0 ? hi.x : lo.x, i & 2 != 0 ? hi.y : lo.y, i & 1 != 0 ? hi.z : lo.z)
            return "(\(p.x),\(p.y),\(p.z))"
        }
        let text = """
        #usda 1.0
        (
            defaultPrim = "Root"
            metersPerUnit = \(mpu)
            upAxis = "\(up)"
        )
        def Xform "Root"
        {
            def Mesh "Box"
            {
                int[] faceVertexCounts = [3,3,3,3,3,3,3,3,3,3,3,3]
                int[] faceVertexIndices = [0,1,3, 0,3,2, 2,3,7, 2,7,6, 6,7,5, 6,5,4, 4,5,1, 4,1,0, 2,6,4, 2,4,0, 7,3,1, 7,1,5]
                point3f[] points = [\(corners.joined(separator: ","))]
            }
        }
        """
        let usda = tmp.appending(path: "box_\(up)_\(mpu).usda")
        try text.write(to: usda, atomically: true, encoding: .utf8)
        guard ext == "usdz" else { return usda }
        let usdz = tmp.appending(path: "box_\(up)_\(mpu).usdz")
        try MetricsFixtures.writeUSDZ(from: usda, to: usdz)
        return usdz
    }

    @MainActor
    private func loadBoth(_ url: URL) async throws -> (loader: TriangleMesh, rkMin: SIMD3<Float>, rkMax: SIMD3<Float>) {
        let entity = try await Entity(contentsOf: url)
        let b = entity.visualBounds(relativeTo: nil)
        let mpu = Double(try await MeshExporter.metersPerUnit(of: url))
        return (try MeshLoader.load(url: url, metersPerUnit: mpu), b.min, b.max)
    }

    func testCorrectionMatrix() throws {
        XCTAssertNil(try MeshLoader.upAxisCorrection([0, 1, 0]))
        let r = try XCTUnwrap(MeshLoader.upAxisCorrection([0, 0, 1]))
        XCTAssertEqual(r * SIMD4<Float>(1, 2, 3, 1), SIMD4<Float>(1, 3, -2, 1))
        XCTAssertEqual(simd_determinant(r), 1, "a rotation: winding and volume sign are kept")
        XCTAssertThrowsError(try MeshLoader.upAxisCorrection([1, 0, 0]))
    }

    /// Loader bounds equal RealityKit's, axis by axis, for Z-up and Y-up, USDA and USDZ,
    /// metres and centimetres. Z-up file point (x, y, z) lands at (x, z, -y).
    @MainActor
    func testBoundsMatchRealityKit() async throws {
        for up in ["Z", "Y"] {
            for mpu in [1.0, 0.01] {
                for ext in ["usda", "usdz"] {
                    let (mesh, rkMin, rkMax) = try await loadBoth(try box(up: up, metersPerUnit: mpu, ext: ext))
                    let b = try XCTUnwrap(MeshGeometry.bounds(mesh))
                    let name = "\(up)-up mpu \(mpu) \(ext)"
                    for k in 0..<3 {
                        XCTAssertEqual(b.min[k], Double(rkMin[k]), accuracy: 1e-6, "\(name) min[\(k)]")
                        XCTAssertEqual(b.max[k], Double(rkMax[k]), accuracy: 1e-6, "\(name) max[\(k)]")
                    }
                    let expectedMin: SIMD3<Double> = up == "Z" ? [0.1, 0.3, -0.22] : [0.1, 0.2, 0.3]
                    for k in 0..<3 { XCTAssertEqual(b.min[k], expectedMin[k], accuracy: 1e-6, "\(name) expected min[\(k)]") }
                }
            }
        }
    }

    /// Height is the file's up extent: Z for a Z-up file (30 mm), Y for a Y-up file (20 mm).
    /// The mesh stays closed with positive volume and outward normals.
    @MainActor
    func testMetricsAndOrientation() async throws {
        for (up, w, h, d) in [("Z", 10.0, 30.0, 20.0), ("Y", 10.0, 20.0, 30.0)] {
            let (mesh, _, _) = try await loadBoth(try box(up: up, metersPerUnit: 0.01, ext: "usdz"))
            let m = try XCTUnwrap(MeshGeometry.metrics(metres: mesh))
            XCTAssertEqual(m.widthMM, w, accuracy: 1e-3, up)
            XCTAssertEqual(m.heightMM, h, accuracy: 1e-3, up)
            XCTAssertEqual(m.depthMM, d, accuracy: 1e-3, up)
            XCTAssertTrue(MeshGeometry.isClosed(mesh), up)
            XCTAssertEqual(MeshGeometry.signedVolume(mesh) * 1e9, 6000, accuracy: 1e-2, "\(up): 10 x 20 x 30 mm3, outward")
            let b = try XCTUnwrap(MeshGeometry.bounds(mesh))
            let centre = (b.min + b.max) / 2
            for t in mesh.triangles {
                let p = mesh.positions[Int(t.x)], q = mesh.positions[Int(t.y)], r = mesh.positions[Int(t.z)]
                let n = simd_cross(q - p, r - p)
                XCTAssertGreaterThan(simd_dot(n, (p + q + r) / 3 - centre), 0, "\(up): normal points inward")
            }
        }
    }

    /// Y-up output is bit-for-bit what the loader produced before the up-axis change:
    /// node transforms times metersPerUnit, nothing else.
    func testYUpUnchanged() throws {
        let url = try box(up: "Y", metersPerUnit: 0.01, ext: "usdz")
        let mesh = try MeshLoader.load(url: url, metersPerUnit: 0.01)
        let asset = MDLAsset(url: url)
        var expected = TriangleMesh()
        for m in asset.childObjects(of: MDLMesh.self).compactMap({ $0 as? MDLMesh }) {
            var world = MeshLoader.worldTransform(of: m)
            let k = Float(0.01)
            world.columns.0 *= k; world.columns.1 *= k; world.columns.2 *= k
            world.columns.3 = SIMD4(world.columns.3.x * k, world.columns.3.y * k, world.columns.3.z * k, 1)
            expected.append(try MeshLoader.triangles(of: m, world: world))
        }
        XCTAssertEqual(mesh, expected)
    }
}
