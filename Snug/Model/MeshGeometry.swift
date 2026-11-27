import Foundation
import simd

/// Triangle soup in one coordinate space. Each triangle is three indices into `positions`.
struct TriangleMesh: Sendable, Equatable {
    var positions: [SIMD3<Double>]
    var triangles: [SIMD3<UInt32>]

    init(positions: [SIMD3<Double>] = [], triangles: [SIMD3<UInt32>] = []) {
        self.positions = positions
        self.triangles = triangles
    }

    /// Appends another mesh, offsetting its indices.
    mutating func append(_ other: TriangleMesh) {
        let base = UInt32(positions.count)
        positions.append(contentsOf: other.positions)
        triangles.append(contentsOf: other.triangles.map { $0 &+ SIMD3(repeating: base) })
    }
}

/// Pure geometry on a TriangleMesh. All results are in the mesh's own units
/// (length, length^2, length^3) except `metrics(metres:)`, which converts.
enum MeshGeometry {
    /// Weld tolerance as a fraction of the bounding-box diagonal.
    /// 1e-6 of a 0.4 m model is 0.4 micrometres: far below any real feature,
    /// far above Float32 rounding of a copied position (about 1e-7 relative).
    static let weldRelativeTolerance = 1e-6

    struct Bounds: Equatable, Sendable {
        var min: SIMD3<Double>
        var max: SIMD3<Double>
        var size: SIMD3<Double> { max - min }
        var diagonal: Double { simd_length(size) }
    }

    /// Axis-aligned bounds of the vertices referenced by triangles. nil when there are none.
    static func bounds(_ mesh: TriangleMesh) -> Bounds? {
        var lo = SIMD3<Double>(repeating: .infinity)
        var hi = SIMD3<Double>(repeating: -.infinity)
        var any = false
        for t in mesh.triangles {
            for k in 0..<3 {
                let p = mesh.positions[Int(t[k])]
                lo = simd_min(lo, p); hi = simd_max(hi, p)
                any = true
            }
        }
        return any ? Bounds(min: lo, max: hi) : nil
    }

    /// Sum of |(b - a) x (c - a)| / 2.
    static func surfaceArea(_ mesh: TriangleMesh) -> Double {
        var sum = 0.0
        for t in mesh.triangles {
            let a = mesh.positions[Int(t.x)], b = mesh.positions[Int(t.y)], c = mesh.positions[Int(t.z)]
            sum += simd_length(simd_cross(b - a, c - a)) / 2
        }
        return sum
    }

    /// Maps every vertex to a representative: vertices closer than `tolerance`
    /// (Euclidean) to an earlier representative take that representative's index.
    /// Grid hashing with cell size = tolerance; the 27 neighbouring cells are searched,
    /// so no pair within tolerance is missed because it straddles a cell boundary.
    static func weld(_ positions: [SIMD3<Double>], tolerance: Double) -> [Int] {
        var map = [Int](repeating: 0, count: positions.count)
        guard tolerance > 0 else {
            // Exact match only.
            var seen: [SIMD3<Double>: Int] = [:]
            for (i, p) in positions.enumerated() {
                if let r = seen[p] { map[i] = r } else { seen[p] = i; map[i] = i }
            }
            return map
        }
        struct Cell: Hashable { var x, y, z: Int64 }
        var grid: [Cell: [Int]] = [:]
        let tol2 = tolerance * tolerance
        for (i, p) in positions.enumerated() {
            let c = Cell(x: Int64((p.x / tolerance).rounded(.down)),
                         y: Int64((p.y / tolerance).rounded(.down)),
                         z: Int64((p.z / tolerance).rounded(.down)))
            var found: Int?
            search: for dx in -1...1 {
                for dy in -1...1 {
                    for dz in -1...1 {
                        guard let reps = grid[Cell(x: c.x + Int64(dx), y: c.y + Int64(dy), z: c.z + Int64(dz))]
                        else { continue }
                        for r in reps where simd_length_squared(positions[r] - p) <= tol2 {
                            found = r
                            break search
                        }
                    }
                }
            }
            if let found {
                map[i] = found
            } else {
                map[i] = i
                grid[c, default: []].append(i)
            }
        }
        return map
    }

    /// Weld tolerance for this mesh: `weldRelativeTolerance` x bounding-box diagonal.
    static func weldTolerance(_ mesh: TriangleMesh) -> Double {
        (bounds(mesh)?.diagonal ?? 0) * weldRelativeTolerance
    }

    /// True when, after welding vertices by position, every edge is used by exactly
    /// two triangles and in opposite directions (a closed, consistently oriented
    /// 2-manifold surface, possibly in several pieces).
    ///
    /// Triangles that collapse after welding (two corners on one welded vertex) have
    /// zero area and are left out of the edge count.
    static func isClosed(_ mesh: TriangleMesh, tolerance: Double? = nil) -> Bool {
        guard !mesh.triangles.isEmpty else { return false }
        let map = weld(mesh.positions, tolerance: tolerance ?? weldTolerance(mesh))
        struct Edge: Hashable { var a: Int; var b: Int }
        // Per undirected edge (a < b): uses as a->b and as b->a.
        var uses: [Edge: (forward: Int, backward: Int)] = [:]
        var counted = 0
        for t in mesh.triangles {
            let v = [map[Int(t.x)], map[Int(t.y)], map[Int(t.z)]]
            if v[0] == v[1] || v[1] == v[2] || v[0] == v[2] { continue }
            counted += 1
            for k in 0..<3 {
                let a = v[k], b = v[(k + 1) % 3]
                if a < b {
                    uses[Edge(a: a, b: b), default: (0, 0)].forward += 1
                } else {
                    uses[Edge(a: b, b: a), default: (0, 0)].backward += 1
                }
            }
        }
        guard counted > 0 else { return false }
        return uses.values.allSatisfy { $0.forward == 1 && $0.backward == 1 }
    }

    /// Divergence theorem: V = sum over triangles of a . (b x c) / 6.
    /// Positions are shifted to the bounds centre first to limit cancellation.
    /// Sign follows winding: positive for outward (counter-clockwise seen from outside).
    static func signedVolume(_ mesh: TriangleMesh) -> Double {
        guard let b = bounds(mesh) else { return 0 }
        let o = (b.min + b.max) / 2
        var sum = 0.0
        for t in mesh.triangles {
            let p = mesh.positions[Int(t.x)] - o, q = mesh.positions[Int(t.y)] - o, r = mesh.positions[Int(t.z)] - o
            sum += simd_dot(p, simd_cross(q, r))
        }
        return sum / 6
    }

    /// |signedVolume| when the mesh is closed, otherwise nil.
    /// The absolute value makes an inward-wound closed mesh report the same volume.
    /// A mesh made of several closed shells with mixed winding is not detected
    /// and would report the difference of the shells.
    static func volume(_ mesh: TriangleMesh, tolerance: Double? = nil) -> Double? {
        guard isClosed(mesh, tolerance: tolerance) else { return nil }
        return abs(signedVolume(mesh))
    }

    /// Converts a mesh in metres to stored metrics: mm, cm2, cm3.
    /// 1 m = 1000 mm; 1 m2 = 10,000 cm2; 1 m3 = 1,000,000 cm3.
    static func metrics(metres mesh: TriangleMesh) -> MeshMetrics? {
        guard let b = bounds(mesh) else { return nil }
        let size = b.size * 1000
        return MeshMetrics(
            widthMM: size.x,
            heightMM: size.y,
            depthMM: size.z,
            surfaceCM2: surfaceArea(mesh) * 10_000,
            volumeCM3: volume(mesh).map { $0 * 1_000_000 },
            triangles: mesh.triangles.count)
    }
}
