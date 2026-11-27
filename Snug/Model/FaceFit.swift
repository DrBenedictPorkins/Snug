import Foundation
import simd

/// Tolerances for face fitting. Placeholders to tune on real scans; all in one place.
enum FaceFitTolerance {
    /// A triangle joins a face if its normal is within this angle of the fitted plane normal.
    static let angleDegrees: Double = 10
    /// ...and all three of its vertices are within this distance of the fitted plane:
    /// this fraction of the model's bounding-box diagonal...
    static let distanceRelative: Double = 0.002
    /// ...but never less than this (millimetres).
    static let distanceFloorMM: Double = 0.5
    /// A tap farther than this from the surface (fraction of the diagonal) finds no face...
    static let seedDistanceRelative: Double = 0.01
    /// ...with this floor (millimetres).
    static let seedDistanceFloorMM: Double = 1
    /// A face is too small to trust with fewer triangles than this...
    static let minTriangles = 20
    /// ...or less area than this fraction of the model's total surface area.
    static let minAreaFraction: Double = 0.01
    /// The plane is refitted each time the region's area has grown by this factor.
    static let refitGrowth: Double = 1.1
}

/// A plane in model world space, metres. `normal` is unit length.
struct FitPlane: Sendable, Equatable {
    var point: SIMD3<Double>
    var normal: SIMD3<Double>

    /// Signed distance from `p` to the plane, metres (positive on the normal side).
    func signedDistance(_ p: SIMD3<Double>) -> Double { simd_dot(p - point, normal) }

    /// Perpendicular foot of `p` on the plane.
    func foot(of p: SIMD3<Double>) -> SIMD3<Double> { p - signedDistance(p) * normal }
}

/// One flat face found around a tap.
struct FittedFace: Sendable, Equatable {
    /// `point` is the area-weighted centroid of the face's triangles; `normal` points
    /// outward, i.e. along the face's average triangle normal (the mesh's winding).
    var plane: FitPlane
    /// Total area of the face's triangles, mm2.
    var areaMM2: Double
    /// Root-mean-square distance of the face's vertices (welded) to the plane, mm.
    var rmsMM: Double
    /// Indices into the mesh's `triangles`, for highlighting. Not stored on disk.
    var triangles: [Int]
    /// The triangle nearest the tap.
    var seedTriangle: Int
    /// True when the face has fewer than `FaceFitTolerance.minTriangles` triangles or
    /// less than `FaceFitTolerance.minAreaFraction` of the model's surface area.
    /// A curved surface ends up here: only a small patch stays within the tolerances.
    var isTooSmall: Bool
}

/// Finds the flat face around a tapped point on a mesh.
///
/// Build once per model (cost grows linearly with triangle count: welding, edge
/// adjacency and a uniform grid of triangles), then call `fit(seed:)` per tap.
/// Immutable after init, so it can be used from any thread.
final class FaceFitter: Sendable {
    let mesh: TriangleMesh
    /// Distance tolerance for this model, metres.
    let distanceTolerance: Double
    /// Farthest a seed may be from the surface, metres.
    let maxSeedDistance: Double
    /// Total surface area, m2.
    let totalArea: Double

    private let welded: [Int]
    private let normals: [SIMD3<Double>]
    private let areas: [Double]
    /// Edge-adjacent triangles of triangle t: neighbours[neighbourStart[t] ..< neighbourStart[t + 1]].
    private let neighbourStart: [Int]
    private let neighbours: [Int]
    private let grid: TriangleGrid

    /// - Parameter mesh: triangles in world space, metres (MeshLoader.load output).
    init(mesh: TriangleMesh) {
        self.mesh = mesh
        let diagonal = MeshGeometry.bounds(mesh)?.diagonal ?? 0
        distanceTolerance = max(diagonal * FaceFitTolerance.distanceRelative, FaceFitTolerance.distanceFloorMM / 1000)
        maxSeedDistance = max(diagonal * FaceFitTolerance.seedDistanceRelative, FaceFitTolerance.seedDistanceFloorMM / 1000)

        let tris = mesh.triangles
        let p = mesh.positions
        var normals = [SIMD3<Double>](repeating: .zero, count: tris.count)
        var areas = [Double](repeating: 0, count: tris.count)
        for (i, t) in tris.enumerated() {
            let c = simd_cross(p[Int(t.y)] - p[Int(t.x)], p[Int(t.z)] - p[Int(t.x)])
            let len = simd_length(c)
            areas[i] = len / 2
            normals[i] = len > 0 ? c / len : .zero
        }
        self.normals = normals
        self.areas = areas
        totalArea = areas.reduce(0, +)

        // Adjacency through welded vertices, so seam duplicates do not cut a face.
        let welded = MeshGeometry.weld(p, tolerance: MeshGeometry.weldTolerance(mesh))
        self.welded = welded
        struct Edge: Hashable { var a: Int; var b: Int }
        var edgeTris: [Edge: [Int]] = [:]
        edgeTris.reserveCapacity(tris.count * 3 / 2)
        for (i, t) in tris.enumerated() {
            let v = [welded[Int(t.x)], welded[Int(t.y)], welded[Int(t.z)]]
            for k in 0..<3 {
                let a = v[k], b = v[(k + 1) % 3]
                if a == b { continue }
                edgeTris[Edge(a: min(a, b), b: max(a, b)), default: []].append(i)
            }
        }
        var lists = [[Int]](repeating: [], count: tris.count)
        for ts in edgeTris.values where ts.count > 1 {
            for i in ts { for j in ts where j != i { lists[i].append(j) } }
        }
        var start = [0]
        start.reserveCapacity(tris.count + 1)
        var flat: [Int] = []
        for l in lists { flat.append(contentsOf: l); start.append(flat.count) }
        neighbourStart = start
        neighbours = flat
        grid = TriangleGrid(mesh: mesh)
    }

    /// Nearest triangle to `point` and the distance to it (metres), or nil when no
    /// triangle lies within `maxSeedDistance`.
    func nearestTriangle(to point: SIMD3<Double>) -> (index: Int, distance: Double)? {
        grid.nearest(to: point, maxDistance: maxSeedDistance, mesh: mesh)
    }

    /// The flat face around `seed` (world space, metres; normally the tapped surface point).
    ///
    /// Returns nil when the seed is farther than `maxSeedDistance` from the mesh.
    ///
    /// Method: start at the triangle nearest the seed and grow across edge-adjacent
    /// triangles. A triangle joins when its normal is within `FaceFitTolerance.angleDegrees`
    /// of the current plane normal and its three vertices are within `distanceTolerance`
    /// of the current plane. The plane is refitted as the face grows: an area-weighted
    /// least-squares fit over the whole surface of the face's triangles (exact second
    /// moments of each triangle, then the eigenvector of the smallest eigenvalue), so the
    /// result does not depend on how finely an area is tessellated. Candidates rejected
    /// before a refit are tried again after it.
    func fit(seed: SIMD3<Double>) -> FittedFace? {
        guard let (seedTri, _) = nearestTriangle(to: seed) else { return nil }
        let cosTol = cos(FaceFitTolerance.angleDegrees * .pi / 180)
        let origin = centroid(seedTri)

        var inRegion = [Bool](repeating: false, count: mesh.triangles.count)
        var queued = [Bool](repeating: false, count: mesh.triangles.count)
        var region: [Int] = []
        var moments = PlaneMoments(origin: origin)
        var plane = FitPlane(point: origin, normal: normals[seedTri])
        var queue: [Int] = []
        var head = 0
        var rejected: [Int] = []
        var areaAtFit = 0.0

        func add(_ t: Int) {
            inRegion[t] = true
            region.append(t)
            moments.add(triangle: corners(t), area: areas[t], normal: normals[t])
            for k in neighbourStart[t]..<neighbourStart[t + 1] {
                let n = neighbours[k]
                if !inRegion[n] && !queued[n] { queued[n] = true; queue.append(n) }
            }
        }
        func accepts(_ t: Int) -> Bool {
            if areas[t] > 0 && simd_dot(normals[t], plane.normal) < cosTol { return false }
            let c = corners(t)
            return abs(plane.signedDistance(c.0)) <= distanceTolerance
                && abs(plane.signedDistance(c.1)) <= distanceTolerance
                && abs(plane.signedDistance(c.2)) <= distanceTolerance
        }

        /// Processes the queue; refits on growth and then retries earlier rejections.
        func drain() {
            while head < queue.count {
                let t = queue[head]; head += 1
                guard accepts(t) else { rejected.append(t); continue }
                add(t)
                if moments.area > areaAtFit * FaceFitTolerance.refitGrowth, let p = moments.plane() {
                    plane = p
                    areaAtFit = moments.area
                    queue.append(contentsOf: rejected)
                    rejected.removeAll()
                }
            }
        }

        queued[seedTri] = true
        add(seedTri)
        areaAtFit = moments.area
        while true {
            drain()
            // Refit on the final region; if the plane moved, retry the rejections once more.
            guard let p = moments.plane() else { break }
            let moved = p != plane
            plane = p
            if !moved || rejected.isEmpty { break }
            let before = region.count
            queue.append(contentsOf: rejected)
            rejected.removeAll()
            drain()
            if region.count == before {
                if let p = moments.plane() { plane = p }
                break
            }
        }

        // RMS over the face's welded vertices.
        var seen = Set<Int>()
        var sum2 = 0.0
        for t in region {
            let tri = mesh.triangles[t]
            for k in 0..<3 {
                let v = Int(tri[k])
                if seen.insert(welded[v]).inserted {
                    let d = plane.signedDistance(mesh.positions[v])
                    sum2 += d * d
                }
            }
        }
        let rms = seen.isEmpty ? 0 : (sum2 / Double(seen.count)).squareRoot()
        let tooSmall = region.count < FaceFitTolerance.minTriangles
            || moments.area < FaceFitTolerance.minAreaFraction * totalArea
        return FittedFace(plane: plane, areaMM2: moments.area * 1_000_000, rmsMM: rms * 1000,
                          triangles: region, seedTriangle: seedTri, isTooSmall: tooSmall)
    }

    private func corners(_ t: Int) -> (SIMD3<Double>, SIMD3<Double>, SIMD3<Double>) {
        let tri = mesh.triangles[t]
        return (mesh.positions[Int(tri.x)], mesh.positions[Int(tri.y)], mesh.positions[Int(tri.z)])
    }

    private func centroid(_ t: Int) -> SIMD3<Double> {
        let c = corners(t)
        return (c.0 + c.1 + c.2) / 3
    }
}

/// Running area-weighted moments of a set of triangles, for the least-squares plane.
///
/// For a triangle with corners a, b, c (s = a + b + c) and area A, integrating over
/// its surface gives first moment A s / 3 and second moment A (a aT + b bT + c cT + s sT) / 12.
/// Coordinates are taken relative to `origin` to limit cancellation.
struct PlaneMoments: Sendable {
    let origin: SIMD3<Double>
    private(set) var area = 0.0
    private var first = SIMD3<Double>.zero
    private var second = simd_double3x3()
    private var normalSum = SIMD3<Double>.zero

    init(origin: SIMD3<Double>) { self.origin = origin }

    mutating func add(triangle: (SIMD3<Double>, SIMD3<Double>, SIMD3<Double>), area a: Double, normal: SIMD3<Double>) {
        let p = triangle.0 - origin, q = triangle.1 - origin, r = triangle.2 - origin
        let s = p + q + r
        area += a
        first += a * s / 3
        second += a / 12 * (outer(p, p) + outer(q, q) + outer(r, r) + outer(s, s))
        normalSum += a * normal
    }

    /// Least-squares plane through the moments: centroid, and the eigenvector of the
    /// smallest eigenvalue of the covariance, oriented along the area-weighted normal.
    /// nil when the area is zero.
    func plane() -> FitPlane? {
        guard area > 0 else { return nil }
        let mean = first / area
        let cov = second * (1 / area) - outer(mean, mean)
        var n = SymmetricEigen.smallestEigenvector(cov)
        if simd_dot(n, normalSum) < 0 { n = -n }
        return FitPlane(point: mean + origin, normal: n)
    }

    private func outer(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> simd_double3x3 {
        simd_double3x3(columns: (a * b.x, a * b.y, a * b.z))
    }
}

/// Eigen-decomposition of a symmetric 3x3 matrix by cyclic Jacobi rotations.
enum SymmetricEigen {
    /// Eigenvalues ascending, with unit eigenvectors as matching columns.
    static func decompose(_ m: simd_double3x3) -> (values: SIMD3<Double>, vectors: simd_double3x3) {
        var a = [[m[0][0], m[1][0], m[2][0]], [m[0][1], m[1][1], m[2][1]], [m[0][2], m[1][2], m[2][2]]]
        var v = [[1.0, 0, 0], [0, 1.0, 0], [0, 0, 1.0]]
        for _ in 0..<50 {
            let off = a[0][1] * a[0][1] + a[0][2] * a[0][2] + a[1][2] * a[1][2]
            let diag = a[0][0] * a[0][0] + a[1][1] * a[1][1] + a[2][2] * a[2][2]
            if off <= 1e-30 * max(diag, 1e-300) { break }
            for (p, q) in [(0, 1), (0, 2), (1, 2)] where a[p][q] != 0 {
                let theta = (a[q][q] - a[p][p]) / (2 * a[p][q])
                let t = (theta >= 0 ? 1.0 : -1.0) / (abs(theta) + (theta * theta + 1).squareRoot())
                let c = 1 / (t * t + 1).squareRoot(), s = t * c
                for k in 0..<3 {
                    let akp = a[k][p], akq = a[k][q]
                    a[k][p] = c * akp - s * akq
                    a[k][q] = s * akp + c * akq
                }
                for k in 0..<3 {
                    let apk = a[p][k], aqk = a[q][k]
                    a[p][k] = c * apk - s * aqk
                    a[q][k] = s * apk + c * aqk
                }
                for k in 0..<3 {
                    let vkp = v[k][p], vkq = v[k][q]
                    v[k][p] = c * vkp - s * vkq
                    v[k][q] = s * vkp + c * vkq
                }
            }
        }
        let order = [0, 1, 2].sorted { a[$0][$0] < a[$1][$1] }
        let values = SIMD3(a[order[0]][order[0]], a[order[1]][order[1]], a[order[2]][order[2]])
        func col(_ j: Int) -> SIMD3<Double> { simd_normalize(SIMD3(v[0][j], v[1][j], v[2][j])) }
        return (values, simd_double3x3(columns: (col(order[0]), col(order[1]), col(order[2]))))
    }

    static func smallestEigenvector(_ m: simd_double3x3) -> SIMD3<Double> { decompose(m).vectors.columns.0 }
}

/// Uniform grid of triangle indices by bounding box, for nearest-triangle queries.
/// Cell size is chosen so the grid has about one cell per triangle over the
/// bounding box; only occupied cells are stored.
struct TriangleGrid: Sendable {
    private struct Cell: Hashable { var x, y, z: Int32 }
    private let origin: SIMD3<Double>
    private let cell: Double
    private let cells: [Cell: [Int32]]
    /// Range of occupied cell indices; rings beyond it hold nothing.
    private let lo: Cell
    private let hi: Cell

    init(mesh: TriangleMesh) {
        let b = MeshGeometry.bounds(mesh)
        origin = b?.min ?? .zero
        let size = b?.size ?? .zero
        let n = Double(max(mesh.triangles.count, 1))
        // Volume per triangle, with each extent floored so flat models still get cells.
        let floor = max(simd_length(size), 1e-9) / 1000
        let vol = max(size.x, floor) * max(size.y, floor) * max(size.z, floor)
        cell = cbrt(vol / n)
        var cells: [Cell: [Int32]] = [:]
        var lo = Cell(x: .max, y: .max, z: .max), hi = Cell(x: .min, y: .min, z: .min)
        for (i, t) in mesh.triangles.enumerated() {
            let a = mesh.positions[Int(t.x)], bb = mesh.positions[Int(t.y)], c = mesh.positions[Int(t.z)]
            let top = Self.index(simd_max(a, simd_max(bb, c)), origin: origin, cell: cell)
            let bottom = Self.index(simd_min(a, simd_min(bb, c)), origin: origin, cell: cell)
            lo = Cell(x: min(lo.x, bottom.x), y: min(lo.y, bottom.y), z: min(lo.z, bottom.z))
            hi = Cell(x: max(hi.x, top.x), y: max(hi.y, top.y), z: max(hi.z, top.z))
            for x in bottom.x...top.x { for y in bottom.y...top.y { for z in bottom.z...top.z {
                cells[Cell(x: x, y: y, z: z), default: []].append(Int32(i))
            } } }
        }
        self.cells = cells
        self.lo = lo
        self.hi = hi
    }

    private static func index(_ p: SIMD3<Double>, origin: SIMD3<Double>, cell: Double) -> Cell {
        // Clamped so a point far outside the model cannot overflow the conversion.
        let q = simd_clamp(((p - origin) / cell).rounded(.down), SIMD3(repeating: -1e9), SIMD3(repeating: 1e9))
        return Cell(x: Int32(clamping: Int(q.x)), y: Int32(clamping: Int(q.y)), z: Int32(clamping: Int(q.z)))
    }

    /// Searches rings of cells outward from the point's cell. A ring r has no point
    /// closer than (r - 1) x cell, so the search stops once the best hit is closer than
    /// that or the rings pass `maxDistance`.
    func nearest(to p: SIMD3<Double>, maxDistance: Double, mesh: TriangleMesh) -> (index: Int, distance: Double)? {
        guard cell > 0, cell.isFinite, p.x.isFinite, p.y.isFinite, p.z.isFinite else { return nil }
        let c = Self.index(p, origin: origin, cell: cell)
        guard !cells.isEmpty else { return nil }
        // Rings past the occupied range, or past maxDistance, cannot hold a hit.
        func reach(_ v: Int32, _ l: Int32, _ h: Int32) -> Int { max(Int(v) - Int(l), Int(h) - Int(v), 0) }
        let toOccupied = max(reach(c.x, lo.x, hi.x), reach(c.y, lo.y, hi.y), reach(c.z, lo.z, hi.z))
        let byDistance = Int(min((maxDistance / cell).rounded(.up), 1e6)) + 1
        let maxRing = min(toOccupied, byDistance)
        var best: (index: Int, distance2: Double)?
        for r in 0...maxRing {
            if let b = best, b.distance2 <= pow(Double(max(r - 1, 0)) * cell, 2) { break }
            for dx in -r...r { for dy in -r...r { for dz in -r...r
                where max(abs(dx), abs(dy), abs(dz)) == r {
                guard let list = cells[Cell(x: c.x &+ Int32(dx), y: c.y &+ Int32(dy), z: c.z &+ Int32(dz))] else { continue }
                for i in list {
                    let t = mesh.triangles[Int(i)]
                    let q = ClosestPoint.onTriangle(p, mesh.positions[Int(t.x)], mesh.positions[Int(t.y)], mesh.positions[Int(t.z)])
                    let d2 = simd_length_squared(q - p)
                    if best == nil || d2 < best!.distance2 { best = (Int(i), d2) }
                }
            } } }
        }
        guard let b = best, b.distance2 <= maxDistance * maxDistance else { return nil }
        return (b.index, b.distance2.squareRoot())
    }
}

enum ClosestPoint {
    /// Closest point to p on triangle abc (Ericson, Real-Time Collision Detection, 5.1.5).
    static func onTriangle(_ p: SIMD3<Double>, _ a: SIMD3<Double>, _ b: SIMD3<Double>, _ c: SIMD3<Double>) -> SIMD3<Double> {
        let ab = b - a, ac = c - a, ap = p - a
        let d1 = simd_dot(ab, ap), d2 = simd_dot(ac, ap)
        if d1 <= 0 && d2 <= 0 { return a }
        let bp = p - b
        let d3 = simd_dot(ab, bp), d4 = simd_dot(ac, bp)
        if d3 >= 0 && d4 <= d3 { return b }
        let vc = d1 * d4 - d3 * d2
        if vc <= 0 && d1 >= 0 && d3 <= 0 { return a + d1 / (d1 - d3) * ab }
        let cp = p - c
        let d5 = simd_dot(ab, cp), d6 = simd_dot(ac, cp)
        if d6 >= 0 && d5 <= d6 { return c }
        let vb = d5 * d2 - d1 * d6
        if vb <= 0 && d2 >= 0 && d6 <= 0 { return a + d2 / (d2 - d6) * ac }
        let va = d3 * d6 - d5 * d4
        if va <= 0 && (d4 - d3) >= 0 && (d5 - d6) >= 0 {
            return b + (d4 - d3) / ((d4 - d3) + (d5 - d6)) * (c - b)
        }
        let denom = 1 / (va + vb + vc)
        return a + ab * (vb * denom) + ac * (vc * denom)
    }
}

/// Distance between two fitted faces.
///
/// Definition, in plain words: the distance from the middle of face A straight across
/// to the plane of face B, and the distance from the middle of face B straight across
/// to the plane of face A, are both measured. The reported distance is their average.
/// The spread is how much the two differ; it is 0 when the faces are exactly parallel
/// and grows as they tilt apart. The angle is the angle between the two faces, 0 when
/// they are parallel (whichever way each faces).
struct FaceToFace: Sendable, Equatable {
    let a: FittedFace
    let b: FittedFace
    /// Angle between the planes, degrees, 0...90. Normals are taken undirected.
    let angleDegrees: Double
    /// Perpendicular distance from A's centroid to plane B, mm.
    let distanceAtoBMM: Double
    /// Perpendicular distance from B's centroid to plane A, mm.
    let distanceBtoAMM: Double
    /// Mean of the two distances, mm. The reported value.
    let distanceMM: Double
    /// |distanceAtoBMM - distanceBtoAMM|, mm.
    let spreadMM: Double
    /// Drawing end points, world metres: A's centroid and its perpendicular foot on plane B.
    let endA: SIMD3<Double>
    let endB: SIMD3<Double>

    init(a: FittedFace, b: FittedFace) {
        self.a = a
        self.b = b
        let c = min(abs(simd_dot(a.plane.normal, b.plane.normal)), 1)
        angleDegrees = acos(c) * 180 / .pi
        distanceAtoBMM = abs(b.plane.signedDistance(a.plane.point)) * 1000
        distanceBtoAMM = abs(a.plane.signedDistance(b.plane.point)) * 1000
        distanceMM = (distanceAtoBMM + distanceBtoAMM) / 2
        spreadMM = abs(distanceAtoBMM - distanceBtoAMM)
        endA = a.plane.point
        endB = b.plane.foot(of: a.plane.point)
    }
}
