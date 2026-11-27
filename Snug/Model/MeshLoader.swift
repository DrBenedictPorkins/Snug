import Foundation
import ModelIO
import simd

enum MeshLoadError: LocalizedError, Equatable {
    case noMesh
    case unsupportedPositionFormat(String)
    case unsupportedIndexType(String)
    case unsupportedTopology(String)
    case indexOutOfRange
    case unsupportedUpAxis(String)

    var errorDescription: String? {
        switch self {
        case .noMesh: "The model contains no triangle mesh."
        case .unsupportedPositionFormat(let s): "Vertex positions are in an unsupported format (\(s))."
        case .unsupportedIndexType(let s): "The index buffer has an unsupported type (\(s))."
        case .unsupportedTopology(let s): "The mesh uses an unsupported primitive type (\(s))."
        case .indexOutOfRange: "The index buffer refers to a vertex that does not exist."
        case .unsupportedUpAxis(let s): "The model's up axis is not supported (\(s))."
        }
    }
}

/// Reads a model file into one world-space TriangleMesh in metres.
///
/// Approach as in MeshExporter: ModelIO for geometry, node transforms multiplied
/// from the mesh up to the root, and the file's metersPerUnit supplied by the
/// caller (ModelIO ignores it; MeshExporter.metersPerUnit(of:) reads it through
/// RealityKit).
///
/// Output is in the viewer's frame (Y up). The stage's upAxis is read from
/// `MDLAsset.upAxis` (ModelIO reports USD's upAxis for .usda and .usdz). A Z-up
/// stage is rotated as RealityKit rotates it on load: -90 degrees about X, so
/// (x, y, z) in the file becomes (x, z, -y). Verified against RealityKit's
/// `Entity(contentsOf:)` root orientation and bounds. Y-up files are not touched.
enum MeshLoader {
    static func load(url: URL, metersPerUnit: Double) throws -> TriangleMesh {
        let asset = MDLAsset(url: url)
        let meshes = asset.childObjects(of: MDLMesh.self).compactMap { $0 as? MDLMesh }
        let upCorrection = meshes.isEmpty ? nil : try upAxisCorrection(asset.upAxis)
        var out = TriangleMesh()
        for mesh in meshes {
            var world = worldTransform(of: mesh)
            if let upCorrection { world = upCorrection * world }
            let k = Float(metersPerUnit)
            world.columns.0 *= k; world.columns.1 *= k; world.columns.2 *= k
            world.columns.3 = SIMD4(world.columns.3.x * k, world.columns.3.y * k, world.columns.3.z * k, 1)
            out.append(try triangles(of: mesh, world: world))
        }
        guard !out.triangles.isEmpty else { throw MeshLoadError.noMesh }
        return out
    }

    /// Rotation that takes a stage with up axis `up` to Y up, as RealityKit does.
    /// nil for Y up (no change). Throws for any axis other than Y or Z (USD allows only these).
    static func upAxisCorrection(_ up: SIMD3<Float>) throws -> simd_float4x4? {
        switch up {
        case [0, 1, 0]:
            return nil
        case [0, 0, 1]:
            // -90 degrees about X: columns are the images of x, y, z.
            return simd_float4x4(columns: ([1, 0, 0, 0], [0, 0, -1, 0], [0, 1, 0, 0], [0, 0, 0, 1]))
        default:
            throw MeshLoadError.unsupportedUpAxis("\(up.x), \(up.y), \(up.z)")
        }
    }

    /// Product of transforms from the object up to the root.
    static func worldTransform(of object: MDLObject) -> simd_float4x4 {
        var m = matrix_identity_float4x4
        var node: MDLObject? = object
        while let n = node {
            if let t = n.transform { m = t.matrix * m }
            node = n.parent
        }
        return m
    }

    /// One mesh's triangles with `world` applied to its positions. Internal for tests.
    static func triangles(of mesh: MDLMesh, world: simd_float4x4) throws -> TriangleMesh {
        let positions = try readPositions(mesh).map { p -> SIMD3<Double> in
            let q = world * SIMD4<Float>(p, 1)
            return SIMD3<Double>(Double(q.x), Double(q.y), Double(q.z))
        }
        var tris: [SIMD3<UInt32>] = []
        for case let sub as MDLSubmesh in mesh.submeshes ?? [] {
            let idx = try readIndices(sub)
            try triangulate(idx, sub: sub, into: &tris)
        }
        let n = UInt32(positions.count)
        guard tris.allSatisfy({ $0.x < n && $0.y < n && $0.z < n }) else {
            throw MeshLoadError.indexOutOfRange
        }
        return TriangleMesh(positions: positions, triangles: tris)
    }

    private static func readPositions(_ mesh: MDLMesh) throws -> [SIMD3<Float>] {
        guard let data = mesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributePosition) else {
            throw MeshLoadError.unsupportedPositionFormat("no position attribute")
        }
        let count = mesh.vertexCount
        var out: [SIMD3<Float>] = []
        out.reserveCapacity(count)
        let base = UnsafeRawPointer(data.dataStart)
        switch data.format {
        case .float3, .float4:
            // Scalar reads: SIMD3<Float> is 16 bytes and would overrun a packed 12-byte position.
            for i in 0..<count {
                let p = base + i * data.stride
                out.append(SIMD3(p.loadUnaligned(as: Float.self),
                                 p.loadUnaligned(fromByteOffset: 4, as: Float.self),
                                 p.loadUnaligned(fromByteOffset: 8, as: Float.self)))
            }
        default:
            throw MeshLoadError.unsupportedPositionFormat("MDLVertexFormat \(data.format.rawValue)")
        }
        withExtendedLifetime(data) {}
        return out
    }

    /// Indices widened to UInt32, for every bit depth ModelIO defines.
    private static func readIndices(_ sub: MDLSubmesh) throws -> [UInt32] {
        let map = sub.indexBuffer.map()
        defer { withExtendedLifetime(map) {} }
        let p = UnsafeRawPointer(map.bytes)
        let n = sub.indexCount
        switch sub.indexType {
        case .uInt8:
            return (0..<n).map { UInt32(p.loadUnaligned(fromByteOffset: $0, as: UInt8.self)) }
        case .uInt16:
            return (0..<n).map { UInt32(p.loadUnaligned(fromByteOffset: $0 * 2, as: UInt16.self)) }
        case .uInt32:
            return (0..<n).map { p.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self) }
        case .invalid:
            throw MeshLoadError.unsupportedIndexType("invalid")
        @unknown default:
            throw MeshLoadError.unsupportedIndexType("raw value \(sub.indexType.rawValue)")
        }
    }

    /// Triangles keep the file's winding. Strips alternate winding per triangle;
    /// quads and polygons are split as a fan from their first corner, which is exact
    /// for convex planar faces. Points and lines have no area and are rejected.
    private static func triangulate(_ idx: [UInt32], sub: MDLSubmesh, into tris: inout [SIMD3<UInt32>]) throws {
        switch sub.geometryType {
        case .triangles:
            guard idx.count % 3 == 0 else { throw MeshLoadError.unsupportedTopology("triangle list length \(idx.count)") }
            for i in stride(from: 0, to: idx.count, by: 3) { tris.append(SIMD3(idx[i], idx[i + 1], idx[i + 2])) }
        case .triangleStrips:
            guard idx.count >= 3 else { return }
            for i in 0..<(idx.count - 2) {
                let t = i % 2 == 0 ? SIMD3(idx[i], idx[i + 1], idx[i + 2]) : SIMD3(idx[i + 1], idx[i], idx[i + 2])
                if t.x != t.y && t.y != t.z && t.x != t.z { tris.append(t) }
            }
        case .quads:
            guard idx.count % 4 == 0 else { throw MeshLoadError.unsupportedTopology("quad list length \(idx.count)") }
            for i in stride(from: 0, to: idx.count, by: 4) { fan(Array(idx[i..<(i + 4)]), into: &tris) }
        case .variableTopology:
            guard let counts = faceCounts(sub) else {
                throw MeshLoadError.unsupportedTopology("variable topology without face counts")
            }
            var i = 0
            for c in counts {
                guard c >= 3, i + c <= idx.count else {
                    throw MeshLoadError.unsupportedTopology("face with \(c) corners")
                }
                fan(Array(idx[i..<(i + c)]), into: &tris)
                i += c
            }
        case .points:
            throw MeshLoadError.unsupportedTopology("points")
        case .lines:
            throw MeshLoadError.unsupportedTopology("lines")
        @unknown default:
            throw MeshLoadError.unsupportedTopology("raw value \(sub.geometryType.rawValue)")
        }
    }

    private static func fan(_ face: [UInt32], into tris: inout [SIMD3<UInt32>]) {
        for k in 1..<(face.count - 1) { tris.append(SIMD3(face[0], face[k], face[k + 1])) }
    }

    /// MDLSubmeshTopology.faceTopology holds one UInt8 corner count per face.
    private static func faceCounts(_ sub: MDLSubmesh) -> [Int]? {
        guard let topo = sub.topology, let buf = topo.faceTopology else { return nil }
        let map = buf.map()
        defer { withExtendedLifetime(map) {} }
        let p = UnsafeRawPointer(map.bytes)
        return (0..<topo.faceCount).map { Int(p.loadUnaligned(fromByteOffset: $0, as: UInt8.self)) }
    }
}
