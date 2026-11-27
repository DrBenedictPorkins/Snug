import XCTest
import simd
@testable import Snug

/// Test meshes for face fitting. Lengths in metres.
enum FaceFitFixtures {
    /// Box from the origin to `size`. Each face is n x n quads (2 triangles each), built
    /// as two halves with their own vertices, so every face has a seam of duplicated
    /// vertices down the middle and every box edge is duplicated too.
    static func box(size: SIMD3<Double>, n: Int, noise: Double = 0, seed: UInt64 = 1) -> TriangleMesh {
        // (origin, u, v) in unit-cube terms, with u x v pointing outward.
        let faces: [(SIMD3<Double>, SIMD3<Double>, SIMD3<Double>)] = [
            ([0, 0, 0], [0, 0, 1], [0, 1, 0]), // -X
            ([1, 0, 0], [0, 1, 0], [0, 0, 1]), // +X
            ([0, 0, 0], [1, 0, 0], [0, 0, 1]), // -Y
            ([0, 1, 0], [0, 0, 1], [1, 0, 0]), // +Y
            ([0, 0, 0], [0, 1, 0], [1, 0, 0]), // -Z
            ([0, 0, 1], [1, 0, 0], [0, 1, 0]), // +Z
        ]
        var mesh = TriangleMesh()
        for (o, u, v) in faces {
            for half in 0..<2 {
                let i0 = half == 0 ? 0 : n / 2, i1 = half == 0 ? n / 2 : n
                sheet(into: &mesh, columns: i0...i1, rows: 0...n) { i, j in
                    (o + u * Double(i) / Double(n) + v * Double(j) / Double(n)) * size
                }
            }
        }
        if noise > 0 { perturb(&mesh, amplitude: noise, seed: seed) }
        return mesh
    }

    /// Grid of quads over (columns x rows) vertex indices; quad (i, j) is wound
    /// p(i,j), p(i+1,j), p(i+1,j+1), p(i,j+1).
    static func sheet(into mesh: inout TriangleMesh, columns: ClosedRange<Int>, rows: ClosedRange<Int>,
                      point: (Int, Int) -> SIMD3<Double>) {
        let base = UInt32(mesh.positions.count)
        let w = UInt32(columns.count)
        for j in rows { for i in columns { mesh.positions.append(point(i, j)) } }
        for j in 0..<UInt32(rows.count - 1) {
            for i in 0..<(w - 1) {
                let a = base + j * w + i, b = a + 1, c = a + w + 1, d = a + w
                mesh.triangles.append([a, b, c])
                mesh.triangles.append([a, c, d])
            }
        }
    }

    /// Moves every distinct position by a uniform random offset in [-a, a] per axis.
    /// Duplicates of one position move together, so seams stay closed.
    static func perturb(_ mesh: inout TriangleMesh, amplitude a: Double, seed: UInt64) {
        var rng = SplitMix64(seed: seed)
        var offsets: [SIMD3<Double>: SIMD3<Double>] = [:]
        for (i, p) in mesh.positions.enumerated() {
            if offsets[p] == nil {
                offsets[p] = SIMD3(rng.uniform(-a, a), rng.uniform(-a, a), rng.uniform(-a, a))
            }
            mesh.positions[i] = p + offsets[p]!
        }
    }

    /// UV sphere, `stacks` x `slices` quads.
    static func sphere(radius r: Double, stacks: Int, slices: Int) -> TriangleMesh {
        var mesh = TriangleMesh()
        sheet(into: &mesh, columns: 0...slices, rows: 0...stacks) { i, j in
            let phi = Double.pi * Double(j) / Double(stacks) - .pi / 2
            let theta = 2 * Double.pi * Double(i) / Double(slices)
            return SIMD3(r * cos(phi) * cos(theta), r * sin(phi), -r * cos(phi) * sin(theta))
        }
        return mesh
    }

    /// Open cylinder side along Y, `rows` x `slices` quads.
    static func cylinder(radius r: Double, height h: Double, rows: Int, slices: Int) -> TriangleMesh {
        var mesh = TriangleMesh()
        sheet(into: &mesh, columns: 0...slices, rows: 0...rows) { i, j in
            let theta = 2 * Double.pi * Double(i) / Double(slices)
            return SIMD3(r * cos(theta), h * Double(j) / Double(rows), -r * sin(theta))
        }
        return mesh
    }
}

struct SplitMix64 {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func uniform(_ lo: Double, _ hi: Double) -> Double {
        lo + (hi - lo) * Double(next() >> 11) / Double(1 << 53)
    }
}

final class FaceFitTests: XCTestCase {
    /// 100 x 60 x 40 mm box.
    private let size = SIMD3<Double>(0.1, 0.06, 0.04)

    func testEigenKnownMatrix() {
        // R diag(3, 1, 2) R^T with R a rotation about (1, 1, 1).
        let q = simd_quatd(angle: 0.7, axis: simd_normalize(SIMD3<Double>(1, 1, 1)))
        let r = simd_double3x3(q)
        let m = r * simd_double3x3(diagonal: [3, 1, 2]) * r.transpose
        let e = SymmetricEigen.decompose(m)
        XCTAssertEqual(e.values.x, 1, accuracy: 1e-12)
        XCTAssertEqual(e.values.y, 2, accuracy: 1e-12)
        XCTAssertEqual(e.values.z, 3, accuracy: 1e-12)
        // Smallest eigenvector is R's second column, up to sign.
        XCTAssertEqual(abs(simd_dot(e.vectors.columns.0, r.columns.1)), 1, accuracy: 1e-12)
    }

    func testClosestPointRegions() {
        let a = SIMD3<Double>(0, 0, 0), b = SIMD3<Double>(1, 0, 0), c = SIMD3<Double>(0, 1, 0)
        func check(_ p: SIMD3<Double>, _ expected: SIMD3<Double>) {
            XCTAssertEqual(simd_distance(ClosestPoint.onTriangle(p, a, b, c), expected), 0, accuracy: 1e-15)
        }
        check([0.2, 0.2, 5], [0.2, 0.2, 0])   // face
        check([-1, -1, 0], a)                 // vertex
        check([0.5, -2, 1], [0.5, 0, 0])      // edge ab
        check([1, 1, 0], [0.5, 0.5, 0])       // edge bc
    }

    /// Opposite faces of an exact box: 100 mm, angle 0, spread 0, area = face area,
    /// all 200 triangles of the face (across its seam) and none of the neighbours.
    func testExactBoxOppositeFaces() throws {
        let mesh = FaceFitFixtures.box(size: size, n: 10)
        let fitter = FaceFitter(mesh: mesh)
        XCTAssertEqual(fitter.distanceTolerance, 0.0005, accuracy: 1e-15, "floor applies: 0.002 x 123 mm < 0.5 mm")
        let a = try XCTUnwrap(fitter.fit(seed: [0, 0.03, 0.02]))
        let b = try XCTUnwrap(fitter.fit(seed: [0.1, 0.03, 0.02]))
        for (face, x) in [(a, 0.0), (b, 0.1)] {
            XCTAssertEqual(face.triangles.count, 200)
            XCTAssertEqual(face.areaMM2, 60 * 40, accuracy: 1e-9)
            XCTAssertEqual(face.rmsMM, 0, accuracy: 1e-9)
            XCTAssertFalse(face.isTooSmall)
            XCTAssertEqual(face.plane.point.y, 0.03, accuracy: 1e-12)
            XCTAssertEqual(face.plane.point.z, 0.02, accuracy: 1e-12)
            for t in face.triangles {
                let tri = mesh.triangles[t]
                for k in 0..<3 { XCTAssertEqual(mesh.positions[Int(tri[k])].x, x, "leaked onto another face") }
            }
        }
        XCTAssertEqual(a.plane.normal.x, -1, accuracy: 1e-12, "outward")
        XCTAssertEqual(b.plane.normal.x, 1, accuracy: 1e-12, "outward")
        let r = FaceToFace(a: a, b: b)
        XCTAssertEqual(r.distanceMM, 100, accuracy: 1e-9)
        XCTAssertEqual(r.distanceAtoBMM, 100, accuracy: 1e-9)
        XCTAssertEqual(r.distanceBtoAMM, 100, accuracy: 1e-9)
        XCTAssertEqual(r.spreadMM, 0, accuracy: 1e-9)
        XCTAssertEqual(r.angleDegrees, 0, accuracy: 1e-6)
        XCTAssertEqual(simd_distance(r.endA, [0, 0.03, 0.02]), 0, accuracy: 1e-12)
        XCTAssertEqual(simd_distance(r.endB, [0.1, 0.03, 0.02]), 0, accuracy: 1e-12)

        // The other two pairs.
        let y = FaceToFace(a: try XCTUnwrap(fitter.fit(seed: [0.05, 0, 0.02])), b: try XCTUnwrap(fitter.fit(seed: [0.05, 0.06, 0.02])))
        XCTAssertEqual(y.distanceMM, 60, accuracy: 1e-9)
        let z = FaceToFace(a: try XCTUnwrap(fitter.fit(seed: [0.05, 0.03, 0])), b: try XCTUnwrap(fitter.fit(seed: [0.05, 0.03, 0.04])))
        XCTAssertEqual(z.distanceMM, 40, accuracy: 1e-9)
        // Adjacent faces read 90 degrees.
        XCTAssertEqual(FaceToFace(a: a, b: y.a).angleDegrees, 90, accuracy: 1e-6)
    }

    /// Vertices moved by uniform noise in [-0.1, 0.1] mm per axis (seed 42). The normal
    /// component has RMS 0.1 / sqrt(3) = 0.0577 mm. A two-point pick of opposite vertices
    /// has error RMS 0.1 x sqrt(2/3) = 0.0816 mm. The face fit must be within 0.02 mm of
    /// 100 mm and under a quarter of the two-point RMS measured on the same mesh.
    func testNoisyBox() throws {
        let a = 0.0001
        let mesh = FaceFitFixtures.box(size: size, n: 10, noise: a, seed: 42)
        let fitter = FaceFitter(mesh: mesh)
        let fa = try XCTUnwrap(fitter.fit(seed: [0, 0.03, 0.02]))
        let fb = try XCTUnwrap(fitter.fit(seed: [0.1, 0.03, 0.02]))
        let r = FaceToFace(a: fa, b: fb)
        let fitError = abs(r.distanceMM - 100)

        // Two-point picks: each -X vertex against the +X vertex with the same grid (y, z).
        let exact = FaceFitFixtures.box(size: size, n: 10)
        var minus: [SIMD2<Double>: Double] = [:], plus: [SIMD2<Double>: Double] = [:]
        for (i, p) in exact.positions.enumerated() {
            let key = SIMD2(p.y, p.z)
            if p.x == 0 { minus[key] = mesh.positions[i].x } else if p.x == 0.1 { plus[key] = mesh.positions[i].x }
        }
        var sum2 = 0.0, count = 0
        for (k, xm) in minus { if let xp = plus[k] { let e = (xp - xm) * 1000 - 100; sum2 += e * e; count += 1 } }
        let twoPointRMS = (sum2 / Double(count)).squareRoot()

        print("NOISY BOX distance=\(r.distanceMM) fitError=\(fitError) twoPointRMS=\(twoPointRMS) pairs=\(count) " +
              "rmsA=\(fa.rmsMM) rmsB=\(fb.rmsMM) trisA=\(fa.triangles.count) trisB=\(fb.triangles.count) " +
              "angle=\(r.angleDegrees) spread=\(r.spreadMM)")
        XCTAssertEqual(count, 121)
        XCTAssertEqual(fa.triangles.count, 200)
        XCTAssertEqual(fb.triangles.count, 200)
        XCTAssertLessThan(fitError, 0.02)
        XCTAssertLessThan(fitError, twoPointRMS / 4)
        let expectedRMS = 0.1 / 3.0.squareRoot()
        XCTAssertEqual(fa.rmsMM, expectedRMS, accuracy: expectedRMS * 0.15)
        XCTAssertEqual(fb.rmsMM, expectedRMS, accuracy: expectedRMS * 0.15)
    }

    /// Sheet A: z = 0 over x 0..100 mm, y 0..50 mm. Sheet B: z = 20 mm + x tan 5 deg
    /// over the same x, y. Centroids at x = 50 mm. Hand computation:
    ///   B centroid to plane A = 20 + 50 tan 5 = 24.37444 mm
    ///   A centroid to plane B = (20 + 50 tan 5) cos 5 = 24.28169 mm
    ///   distance = mean, spread = (20 + 50 tan 5)(1 - cos 5) = 0.09275 mm.
    func testWedgeFiveDegrees() throws {
        let theta = 5 * Double.pi / 180, h0 = 0.02
        var mesh = TriangleMesh()
        FaceFitFixtures.sheet(into: &mesh, columns: 0...10, rows: 0...10) { i, j in
            SIMD3(0.01 * Double(i), 0.005 * Double(j), 0)
        }
        FaceFitFixtures.sheet(into: &mesh, columns: 0...10, rows: 0...10) { i, j in
            let x = 0.01 * Double(i)
            return SIMD3(x, 0.005 * Double(j), h0 + x * tan(theta))
        }
        let fitter = FaceFitter(mesh: mesh)
        let a = try XCTUnwrap(fitter.fit(seed: [0.05, 0.025, 0]))
        let b = try XCTUnwrap(fitter.fit(seed: [0.05, 0.025, h0 + 0.05 * tan(theta)]))
        XCTAssertEqual(a.triangles.count, 200)
        XCTAssertEqual(b.triangles.count, 200)
        XCTAssertEqual(b.areaMM2, 100 / cos(theta) * 50, accuracy: 1e-9)
        let r = FaceToFace(a: a, b: b)
        let d = (h0 + 0.05 * tan(theta)) * 1000
        XCTAssertEqual(d, 24.37444, accuracy: 1e-5)
        XCTAssertEqual(r.angleDegrees, 5, accuracy: 1e-9)
        XCTAssertEqual(r.distanceBtoAMM, d, accuracy: 1e-9)
        XCTAssertEqual(r.distanceAtoBMM, d * cos(theta), accuracy: 1e-9)
        XCTAssertEqual(r.distanceMM, d * (1 + cos(theta)) / 2, accuracy: 1e-9)
        XCTAssertEqual(r.spreadMM, d * (1 - cos(theta)), accuracy: 1e-9)
        XCTAssertEqual(r.spreadMM, 0.09275, accuracy: 1e-5)
        // End B is A's centroid dropped perpendicular onto plane B.
        XCTAssertEqual(abs(b.plane.signedDistance(r.endB)), 0, accuracy: 1e-12)
        XCTAssertEqual(simd_distance(r.endA, r.endB) * 1000, r.distanceAtoBMM, accuracy: 1e-9)
    }

    /// Sphere of radius 50 mm (128 x 64 quads): only a small patch stays within 0.5 mm
    /// of a plane, so the face is flagged too small.
    func testSphereIsFlaggedTooSmall() throws {
        let mesh = FaceFitFixtures.sphere(radius: 0.05, stacks: 64, slices: 128)
        let fitter = FaceFitter(mesh: mesh)
        let f = try XCTUnwrap(fitter.fit(seed: [0.05, 0, 0]))
        print("SPHERE triangles=\(f.triangles.count) areaMM2=\(f.areaMM2) fraction=\(f.areaMM2 / (fitter.totalArea * 1e6)) rms=\(f.rmsMM)")
        XCTAssertTrue(f.isTooSmall)
        XCTAssertLessThan(f.areaMM2, FaceFitTolerance.minAreaFraction * fitter.totalArea * 1e6)
    }

    /// Recorded limitation, not a pass/fail on accuracy: a cylinder side is flat along
    /// its axis, so a long strip up to 2 x sqrt(4 R tol) wide fits within the tolerance.
    func testCylinderStripIsReported() throws {
        let mesh = FaceFitFixtures.cylinder(radius: 0.05, height: 0.1, rows: 50, slices: 256)
        let fitter = FaceFitter(mesh: mesh)
        let f = try XCTUnwrap(fitter.fit(seed: [0.05, 0.05, 0]))
        print("CYLINDER triangles=\(f.triangles.count) areaMM2=\(f.areaMM2) fraction=\(f.areaMM2 / (fitter.totalArea * 1e6)) " +
              "rms=\(f.rmsMM) tooSmall=\(f.isTooSmall)")
        // Strip width bound: the best-fit plane sits inside the arc, so vertices may lie
        // 0.5 mm on either side: sagitta up to 1 mm at R 50 mm -> half-width sqrt(2 x 50 x 1) = 10 mm.
        XCTAssertLessThanOrEqual(f.areaMM2, 2 * 10.01 * 100)
    }

    /// Seeds farther than maxSeedDistance (max(1% of diagonal, 1 mm) = 1.233 mm here) give nil.
    func testSeedDistance() throws {
        let fitter = FaceFitter(mesh: FaceFitFixtures.box(size: size, n: 10))
        XCTAssertEqual(fitter.maxSeedDistance, 0.01 * simd_length(size), accuracy: 1e-15)
        XCTAssertNotNil(fitter.fit(seed: [0.101, 0.03, 0.02]))
        XCTAssertNil(fitter.fit(seed: [0.102, 0.03, 0.02]))
        XCTAssertNil(fitter.fit(seed: [0.2, 0.03, 0.02]))
        XCTAssertNil(fitter.fit(seed: [.nan, 0, 0]))
        XCTAssertNil(fitter.fit(seed: [1e300, 0, 0]))
        let near = try XCTUnwrap(fitter.nearestTriangle(to: [0.101, 0.03, 0.02]))
        XCTAssertEqual(near.distance, 0.001, accuracy: 1e-12)
    }

    func testEmptyMesh() {
        XCTAssertNil(FaceFitter(mesh: TriangleMesh()).fit(seed: .zero))
    }

    /// 50,700 triangles (65 x 65 quads per face). Times the one-off index build and a tap
    /// on a face of 8,450 triangles. Debug build in the simulator; release on device is faster.
    func testTiming50k() throws {
        let mesh = FaceFitFixtures.box(size: size, n: 65)
        XCTAssertEqual(mesh.triangles.count, 50_700)
        let clock = ContinuousClock()
        var fitter: FaceFitter!
        let build = clock.measure { fitter = FaceFitter(mesh: mesh) }
        var face: FittedFace?
        let tap = clock.measure { face = fitter.fit(seed: [0.1, 0.03, 0.02]) }
        var near: (index: Int, distance: Double)?
        let nearest = clock.measure { near = fitter.nearestTriangle(to: [0.05, 0.03, 0.04]) }
        print("TIMING 50k: build=\(build) tap=\(tap) nearestOnly=\(nearest) faceTriangles=\(face?.triangles.count ?? -1)")
        XCTAssertEqual(face?.triangles.count, 2 * 65 * 65)
        XCTAssertNotNil(near)
        XCTAssertLessThan(tap, .seconds(1))
    }

    /// Local only: set TEST_RUNNER_SNUG_REAL_MODEL to a USDZ path.
    @MainActor
    func testRealModelIfProvided() async throws {
        guard let path = ProcessInfo.processInfo.environment["SNUG_REAL_MODEL"],
              FileManager.default.fileExists(atPath: path) else { throw XCTSkip("SNUG_REAL_MODEL not set") }
        let url = URL(filePath: path)
        let mpu = Double(try await MeshExporter.metersPerUnit(of: url))
        let mesh = try MeshLoader.load(url: url, metersPerUnit: mpu)
        let clock = ContinuousClock()
        var fitter: FaceFitter!
        let build = clock.measure { fitter = FaceFitter(mesh: mesh) }
        // Lowest vertex (dish base) and the vertices farthest out along +X and -Z (dish side/rim).
        let lowest = mesh.positions.min { $0.y < $1.y }!
        let maxX = mesh.positions.max { $0.x < $1.x }!
        let minZ = mesh.positions.min { $0.z < $1.z }!
        for (name, seed) in [("lowest", lowest), ("maxX", maxX), ("minZ", minZ)] {
            var f: FittedFace?
            let t = clock.measure { f = fitter.fit(seed: seed) }
            if let f {
                print("REAL \(name) seed=\(seed) tris=\(f.triangles.count) areaMM2=\(f.areaMM2) rmsMM=\(f.rmsMM) " +
                      "normal=\(f.plane.normal) tooSmall=\(f.isTooSmall) time=\(t)")
            } else {
                print("REAL \(name) nil")
            }
        }
        print("REAL build=\(build) distTolMM=\(fitter.distanceTolerance * 1000)")
        // Survey: seed at every 250th triangle's centroid; report the largest face found.
        var largest: FittedFace?
        var flagged = 0, total = 0
        for t in stride(from: 0, to: mesh.triangles.count, by: 250) {
            let tri = mesh.triangles[t]
            let seed = (mesh.positions[Int(tri.x)] + mesh.positions[Int(tri.y)] + mesh.positions[Int(tri.z)]) / 3
            guard let f = fitter.fit(seed: seed) else { continue }
            total += 1
            if f.isTooSmall { flagged += 1 }
            if f.areaMM2 > (largest?.areaMM2 ?? 0) { largest = f }
        }
        if let l = largest {
            print("REAL survey fits=\(total) flagged=\(flagged) largest: tris=\(l.triangles.count) areaMM2=\(l.areaMM2) " +
                  "rmsMM=\(l.rmsMM) centroid=\(l.plane.point) normal=\(l.plane.normal) tooSmall=\(l.isTooSmall)")
        }
    }
}

final class FaceFitMeasurementTests: XCTestCase {
    /// Exactly what the current app writes for a point measurement (sorted keys).
    func testOldFormatDecodesAsPoints() throws {
        let json = """
        [
          {
            "distanceMM" : 50,
            "id" : "6F9619FF-8B86-D011-B42D-00C04FC964FF",
            "label" : "M1",
            "pointA" : [0, 0, 0],
            "pointB" : [0.03, 0.04, 0]
          }
        ]
        """
        let items = try JSONDecoder().decode([SnugMeasurement].self, from: Data(json.utf8))
        XCTAssertEqual(items.count, 1)
        let m = items[0]
        XCTAssertEqual(m.kind, .points)
        XCTAssertNil(m.faces)
        XCTAssertEqual(m.label, "M1")
        XCTAssertEqual(m.distanceMM, 50)
        XCTAssertEqual(m.pointB, [0.03, 0.04, 0])
        XCTAssertEqual(m.id, UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF"))
        XCTAssertEqual(m, SnugMeasurement(id: m.id, label: "M1", pointA: [0, 0, 0], pointB: [0.03, 0.04, 0])
                       .with { $0.distanceMM = 50 })
    }

    func testFaceMeasurementRoundTripAndFields() throws {
        let fitter = FaceFitter(mesh: FaceFitFixtures.box(size: [0.1, 0.06, 0.04], n: 10))
        let r = FaceToFace(a: try XCTUnwrap(fitter.fit(seed: [0, 0.03, 0.02])),
                           b: try XCTUnwrap(fitter.fit(seed: [0.1, 0.03, 0.02])))
        let m = SnugMeasurement(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, label: "W", faceToFace: r)
        XCTAssertEqual(m.kind, .faces)
        XCTAssertEqual(m.distanceMM, 100, accuracy: 1e-9)
        XCTAssertEqual(m.pointA, [0, 0.03, 0.02])
        XCTAssertEqual(m.pointB, [0.1, 0.03, 0.02])
        let f = try XCTUnwrap(m.faces)
        XCTAssertEqual(f.normalA, [-1, 0, 0])
        XCTAssertEqual(f.normalB, [1, 0, 0])
        XCTAssertEqual(f.areaAMM2, 2400, accuracy: 1e-9)
        XCTAssertEqual(f.spreadMM, 0, accuracy: 1e-9)

        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "measurements.json")
        let point = SnugMeasurement(label: "M1", pointA: .zero, pointB: [0, 0, 0.01])
        try MeasurementFile.save([point, m], to: url)
        print("FACE JSON:\n" + String(decoding: try Data(contentsOf: url), as: UTF8.self))
        XCTAssertEqual(try MeasurementFile.load(from: url), [point, m])
    }
}

private extension SnugMeasurement {
    func with(_ change: (inout SnugMeasurement) -> Void) -> SnugMeasurement {
        var copy = self; change(&copy); return copy
    }
}
