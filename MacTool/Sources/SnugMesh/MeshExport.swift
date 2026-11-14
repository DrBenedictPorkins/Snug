import Foundation
import ModelIO
import RealityKit
import simd

public struct BoundsMM: Equatable, Sendable {
    public var min: SIMD3<Float>
    public var max: SIMD3<Float>
    public var size: SIMD3<Float> { max - min }

    public var summary: String {
        let s = size
        return String(format: "%.1f x %.1f x %.1f mm", s.x, s.y, s.z)
    }
}

public enum MeshExportError: Error, CustomStringConvertible {
    case noMeshes
    case exportFailed(String)

    public var description: String {
        switch self {
        case .noMeshes: return "asset contains no meshes"
        case .exportFailed(let m): return "mesh export failed: \(m)"
        }
    }
}

public struct ExportResult: Sendable {
    public let url: URL
    public let format: String
    public let usedFallback: Bool
    public let bounds: BoundsMM
}

public enum MeshExport {
    /// The file's USD metersPerUnit. ModelIO ignores it and returns raw file
    /// units; RealityKit applies it as the scale of the loaded root entity.
    @MainActor
    public static func metersPerUnit(of url: URL) async throws -> Float {
        let root = try await Entity(contentsOf: url)
        return root.scale.x
    }

    /// Collects every MDLMesh with its world transform, bakes the transform and `scale`
    /// into the vertex positions, and returns a flat asset of the baked meshes.
    public static func bakedAsset(from asset: MDLAsset, scale: Float) throws -> MDLAsset {
        var meshes: [(MDLMesh, simd_float4x4)] = []
        func walk(_ obj: MDLObject, _ parent: simd_float4x4) {
            let local = obj.transform?.matrix ?? matrix_identity_float4x4
            let world = parent * local
            if let mesh = obj as? MDLMesh { meshes.append((mesh, world)) }
            for child in obj.children.objects { walk(child, world) }
        }
        for i in 0..<asset.count { walk(asset.object(at: i), matrix_identity_float4x4) }
        guard !meshes.isEmpty else { throw MeshExportError.noMeshes }

        let out = MDLAsset()
        for (mesh, world) in meshes {
            guard let attr = mesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributePosition,
                                                     as: .float3) else { continue }
            let base = attr.dataStart
            for v in 0..<mesh.vertexCount {
                let p = base.advanced(by: v * attr.stride).assumingMemoryBound(to: Float.self)
                let w = world * SIMD4<Float>(p[0], p[1], p[2], 1)
                p[0] = w.x * scale
                p[1] = w.y * scale
                p[2] = w.z * scale
            }
            mesh.transform = nil
            mesh.children = MDLObjectContainer()
            out.add(mesh)
        }
        guard out.count > 0 else { throw MeshExportError.noMeshes }
        return out
    }

    /// Axis-aligned bounds of all mesh vertices in an asset, after transforms.
    public static func bounds(of asset: MDLAsset) -> BoundsMM? {
        var lo = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var hi = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        var any = false
        func walk(_ obj: MDLObject, _ parent: simd_float4x4) {
            let world = parent * (obj.transform?.matrix ?? matrix_identity_float4x4)
            if let mesh = obj as? MDLMesh,
               let attr = mesh.vertexAttributeData(forAttributeNamed: MDLVertexAttributePosition, as: .float3) {
                for v in 0..<mesh.vertexCount {
                    let p = attr.dataStart.advanced(by: v * attr.stride).assumingMemoryBound(to: Float.self)
                    let w = world * SIMD4<Float>(p[0], p[1], p[2], 1)
                    let q = SIMD3<Float>(w.x, w.y, w.z)
                    lo = simd_min(lo, q); hi = simd_max(hi, q); any = true
                }
            }
            for c in obj.children.objects { walk(c, world) }
        }
        for i in 0..<asset.count { walk(asset.object(at: i), matrix_identity_float4x4) }
        return any ? BoundsMM(min: lo, max: hi) : nil
    }

    /// Bakes transforms, scales metres -> millimetres, and exports STL (OBJ fallback).
    /// `destination` is the desired STL URL; the extension is swapped to .obj on fallback.
    public static func exportMillimetres(asset: MDLAsset, destination: URL, scale: Float = 1000) throws -> ExportResult {
        let baked = try bakedAsset(from: asset, scale: scale)
        guard let bounds = bounds(of: baked) else { throw MeshExportError.noMeshes }
        var url = destination
        var fallback = false
        var ext = "stl"
        if !MDLAsset.canExportFileExtension("stl") {
            url = destination.deletingPathExtension().appendingPathExtension("obj")
            ext = "obj"
            fallback = true
            guard MDLAsset.canExportFileExtension("obj") else {
                throw MeshExportError.exportFailed("neither STL nor OBJ export is available")
            }
        }
        do { try baked.export(to: url) } catch { throw MeshExportError.exportFailed("\(error)") }
        return ExportResult(url: url, format: ext, usedFallback: fallback, bounds: bounds)
    }
}
