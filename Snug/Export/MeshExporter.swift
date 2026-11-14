import Foundation
import ModelIO
import RealityKit
import simd

enum ExportError: LocalizedError {
    case noMesh
    case unsupportedVertexFormat
    case exportFailed(String)
    case zipFailed(String)

    var errorDescription: String? {
        switch self {
        case .noMesh: "The model contains no mesh."
        case .unsupportedVertexFormat: "The model's vertex positions are not in a supported format."
        case .exportFailed(let s): "Mesh export failed: \(s)"
        case .zipFailed(let s): "Images zip failed: \(s)"
        }
    }
}

/// Result of a mesh export.
struct MeshExportResult: Sendable {
    let url: URL
    /// True when STL was written; false when the OBJ fallback was used.
    let isSTL: Bool
    /// Bounding-box size in millimetres (x, y, z).
    let sizeMM: SIMD3<Double>
}

/// Non-UI export logic.
enum MeshExporter {
    static var canExportSTL: Bool { MDLAsset.canExportFileExtension("stl") }

    /// The file's USD metersPerUnit. ModelIO ignores it and returns raw file
    /// units; RealityKit applies it as the scale of the loaded root entity.
    @MainActor
    static func metersPerUnit(of source: URL) async throws -> Float {
        let root = try await Entity(contentsOf: source)
        return root.scale.x
    }

    /// Loads `source`, bakes node transforms and a (1000 x metersPerUnit) scale
    /// into the vertex data, and writes STL (or OBJ if unavailable) to `directory`.
    static func exportMesh(
        source: URL, name: String, directory: URL, metersPerUnit: Float, forceOBJ: Bool = false
    ) throws -> MeshExportResult {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)

        let asset = MDLAsset(url: source)
        asset.loadTextures()
        let meshes = asset.childObjects(of: MDLMesh.self).compactMap { $0 as? MDLMesh }
        guard !meshes.isEmpty else { throw ExportError.noMesh }

        // World transforms must be read before any are cleared.
        let worlds = meshes.map { worldTransform(of: $0) }
        var lo = SIMD3<Double>(repeating: .infinity)
        var hi = SIMD3<Double>(repeating: -.infinity)
        for (mesh, world) in zip(meshes, worlds) {
            let k = 1000 * metersPerUnit
            var m = world
            m.columns.0 *= k; m.columns.1 *= k; m.columns.2 *= k
            m.columns.3 = SIMD4(m.columns.3.x * k, m.columns.3.y * k, m.columns.3.z * k, 1)
            try bake(mesh, matrix: m, lo: &lo, hi: &hi)
        }

        let out = MDLAsset()
        // Transforms are baked into the vertices; reset every node above each
        // mesh so the writer cannot apply them a second time.
        for mesh in meshes {
            var node: MDLObject? = mesh
            while let n = node {
                n.transform = MDLTransform(matrix: matrix_identity_float4x4)
                node = n.parent
            }
        }
        for mesh in meshes { out.add(mesh) }

        let useSTL = canExportSTL && !forceOBJ
        let ext = useSTL ? "stl" : "obj"
        let dest = directory.appending(path: "\(name)_mm.\(ext)")
        try? fm.removeItem(at: dest)
        do {
            try out.export(to: dest)
        } catch {
            throw ExportError.exportFailed(error.localizedDescription)
        }
        guard fm.fileExists(atPath: dest.path) else {
            throw ExportError.exportFailed("no file was written")
        }
        return MeshExportResult(url: dest, isSTL: useSTL, sizeMM: hi - lo)
    }

    /// Product of transforms from the object up to the root.
    private static func worldTransform(of object: MDLObject) -> simd_float4x4 {
        var m = matrix_identity_float4x4
        var node: MDLObject? = object
        while let n = node {
            if let t = n.transform { m = t.matrix * m }
            node = n.parent
        }
        return m
    }

    /// Rewrites positions in place: p' = matrix * p. Updates running bounds.
    private static func bake(
        _ mesh: MDLMesh, matrix: simd_float4x4,
        lo: inout SIMD3<Double>, hi: inout SIMD3<Double>
    ) throws {
        guard let attr = mesh.vertexAttributeData(
            forAttributeNamed: MDLVertexAttributePosition, as: .float3) else {
            throw ExportError.unsupportedVertexFormat
        }
        let layouts = mesh.vertexDescriptor.layouts
        guard let desc = mesh.vertexDescriptor.attributes.compactMap({ $0 as? MDLVertexAttribute })
            .first(where: { $0.name == MDLVertexAttributePosition }),
              let layout = layouts[desc.bufferIndex] as? MDLVertexBufferLayout,
              desc.bufferIndex < mesh.vertexBuffers.count else {
            throw ExportError.unsupportedVertexFormat
        }
        _ = attr
        let buffer = mesh.vertexBuffers[desc.bufferIndex]
        let map = buffer.map()
        let base = map.bytes
        for i in 0..<mesh.vertexCount {
            let ptr = base + desc.offset + i * layout.stride
            // Three scalar accesses: SIMD3<Float> is 16 bytes and would
            // overrun a tightly packed 12-byte position.
            let px = ptr.loadUnaligned(as: Float.self)
            let py = ptr.loadUnaligned(fromByteOffset: 4, as: Float.self)
            let pz = ptr.loadUnaligned(fromByteOffset: 8, as: Float.self)
            let q = matrix * SIMD4<Float>(px, py, pz, 1)
            ptr.storeBytes(of: q.x, as: Float.self)
            ptr.storeBytes(of: q.y, toByteOffset: 4, as: Float.self)
            ptr.storeBytes(of: q.z, toByteOffset: 8, as: Float.self)
            let d = SIMD3<Double>(Double(q.x), Double(q.y), Double(q.z))
            lo = simd_min(lo, d); hi = simd_max(hi, d)
        }
    }

    // MARK: Zip

    /// Zips `folder` into `<directory>/<name>_Images.zip` using
    /// NSFileCoordinator's `.forUploading` (no third-party code).
    static func zipFolder(_ folder: URL, name: String, directory: URL) throws -> URL {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let dest = directory.appending(path: "\(name)_Images.zip")
        try? fm.removeItem(at: dest)

        var coordError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(
            readingItemAt: folder, options: .forUploading, error: &coordError
        ) { zipURL in
            do { try fm.copyItem(at: zipURL, to: dest) } catch { copyError = error }
        }
        if let e = coordError ?? copyError {
            throw ExportError.zipFailed(e.localizedDescription)
        }
        guard fm.fileExists(atPath: dest.path) else {
            throw ExportError.zipFailed("no archive was produced")
        }
        return dest
    }
}
