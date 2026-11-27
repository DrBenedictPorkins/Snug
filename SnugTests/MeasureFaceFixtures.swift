import Foundation
import simd
@testable import Snug

/// Models with flat faces for the face-to-face tests. Lengths in metres.
enum MeasureFaceFixtures {
    /// A plate (100 x 20 x 60 mm from the origin) with a block (40 x 30 x 40 mm) floating above it,
    /// 20 mm clear: a stand-in for a box with a step. Every face is a subdivided grid, so each is a
    /// face the fitter accepts. Plate top y = 0.02, block bottom y = 0.04, block top y = 0.07.
    static func stepMesh() -> TriangleMesh {
        var mesh = FaceFitFixtures.box(size: [0.1, 0.02, 0.06], n: 10)
        var block = FaceFitFixtures.box(size: [0.04, 0.03, 0.04], n: 10)
        block.positions = block.positions.map { $0 + [0.03, 0.04, 0.01] }
        mesh.append(block)
        return mesh
    }

    /// USDA text for a triangle mesh. `scale` multiplies the points (file units), and `metersPerUnit`
    /// should be its inverse for the same physical size.
    static func usda(_ mesh: TriangleMesh, upAxis: String, metersPerUnit: Double, scale: Double = 1) -> String {
        let points = mesh.positions.map { p -> String in
            let q = p * scale
            return "(\(Float(q.x)), \(Float(q.y)), \(Float(q.z)))"
        }.joined(separator: ", ")
        let counts = [String](repeating: "3", count: mesh.triangles.count).joined(separator: ", ")
        let indices = mesh.triangles.map { "\($0.x), \($0.y), \($0.z)" }.joined(separator: ", ")
        return """
        #usda 1.0
        (
            defaultPrim = "Root"
            metersPerUnit = \(metersPerUnit)
            upAxis = "\(upAxis)"
        )
        def Xform "Root"
        {
            def Material "Grey"
            {
                token outputs:surface.connect = </Root/Grey/Surface.outputs:surface>
                def Shader "Surface"
                {
                    uniform token info:id = "UsdPreviewSurface"
                    color3f inputs:diffuseColor = (0.62, 0.66, 0.70)
                    float inputs:roughness = 0.8
                    token outputs:surface
                }
            }
            def Mesh "Step" (
                prepend apiSchemas = ["MaterialBindingAPI"]
            )
            {
                rel material:binding = </Root/Grey>
                int[] faceVertexCounts = [\(counts)]
                int[] faceVertexIndices = [\(indices)]
                point3f[] points = [\(points)]
            }
        }
        """
    }

    /// Writes the mesh as a USDZ in a fresh temporary folder.
    static func writeUSDZ(_ mesh: TriangleMesh, upAxis: String = "Y", metersPerUnit: Double = 1,
                          scale: Double = 1) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "FaceFixture-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let usda = dir.appending(path: "model.usda")
        try Self.usda(mesh, upAxis: upAxis, metersPerUnit: metersPerUnit, scale: scale)
            .write(to: usda, atomically: true, encoding: .utf8)
        let usdz = dir.appending(path: "model.usdz")
        try MetricsFixtures.writeUSDZ(from: usda, to: usdz)
        return usdz
    }
}
