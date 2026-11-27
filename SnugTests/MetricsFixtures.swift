import Foundation
import ModelIO
import RealityKit
@testable import Snug

/// Model files with known geometry for the metrics, thumbnail and post-processor tests.
enum MetricsFixtures {
    /// Tetrahedron (0,0,0),(1,0,0),(0,1,0),(0,0,1) under two nested transforms:
    /// Root: translate (1,2,3) then scale 2; Inner: translate (0.5,0,0).
    /// World point = (2(x + 0.5) + 1, 2y + 2, 2z + 3): bounds (2,2,3)-(4,4,5), volume 8/6.
    static func nestedTetrahedronUSDA(in dir: URL) throws -> URL {
        let text = """
        #usda 1.0
        (
            defaultPrim = "Root"
            metersPerUnit = 1
            upAxis = "Y"
        )
        def Xform "Root"
        {
            double3 xformOp:translate = (1, 2, 3)
            float3 xformOp:scale = (2, 2, 2)
            uniform token[] xformOpOrder = ["xformOp:translate", "xformOp:scale"]
            def Xform "Inner"
            {
                double3 xformOp:translate = (0.5, 0, 0)
                uniform token[] xformOpOrder = ["xformOp:translate"]
                def Mesh "Tet"
                {
                    int[] faceVertexCounts = [3, 3, 3, 3]
                    int[] faceVertexIndices = [0, 2, 1, 0, 1, 3, 0, 3, 2, 1, 2, 3]
                    point3f[] points = [(0, 0, 0), (1, 0, 0), (0, 1, 0), (0, 0, 1)]
                }
            }
        }
        """
        let url = dir.appending(path: "tet.usda")
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// Cube of side `size` file units as 12 outward triangles, sharing UnitFixture's corners.
    /// SceneKit renders triangles reliably; its quad path did not (see ScanThumbnail).
    static func triangleCubeUSDA(in dir: URL, metersPerUnit: Double, size s: Double) throws -> URL {
        let text = """
        #usda 1.0
        (
            defaultPrim = "Root"
            metersPerUnit = \(metersPerUnit)
            upAxis = "Y"
        )
        def Xform "Root"
        {
            def Mesh "Cube"
            {
                int[] faceVertexCounts = [3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3]
                int[] faceVertexIndices = [0,1,3, 0,3,2, 2,3,7, 2,7,6, 6,7,5, 6,5,4, 4,5,1, 4,1,0, 2,6,4, 2,4,0, 7,3,1, 7,1,5]
                point3f[] points = [(0,0,0),(0,0,\(s)),(0,\(s),0),(0,\(s),\(s)),(\(s),0,0),(\(s),0,\(s)),(\(s),\(s),0),(\(s),\(s),\(s))]
            }
        }
        """
        let url = dir.appending(path: "tricube.usda")
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// Packs a USDA layer into a USDZ: an uncompressed zip whose single entry's data
    /// starts on a 64-byte boundary (USDZ package rules). ModelIO cannot write USDZ,
    /// and RealityKit's Entity.write(to:) output failed to re-import in the simulator.
    static func writeUSDZ(from source: URL, to dest: URL) throws {
        let payload = try Data(contentsOf: source)
        let name = Data("model.usda".utf8)
        let crc = crc32(payload)
        let pad = (64 - (30 + name.count + 4) % 64) % 64
        var extra = Data()
        extra.append(le16(0x1986)); extra.append(le16(UInt16(pad))); extra.append(Data(count: pad))

        var zip = Data()
        zip.append(le32(0x04034b50)); zip.append(le16(20)); zip.append(le16(0)); zip.append(le16(0))
        zip.append(le16(0)); zip.append(le16(0x21)); zip.append(le32(crc))
        zip.append(le32(UInt32(payload.count))); zip.append(le32(UInt32(payload.count)))
        zip.append(le16(UInt16(name.count))); zip.append(le16(UInt16(extra.count)))
        zip.append(name); zip.append(extra)
        precondition(zip.count % 64 == 0)
        zip.append(payload)

        let cdOffset = zip.count
        zip.append(le32(0x02014b50)); zip.append(le16(20)); zip.append(le16(20)); zip.append(le16(0))
        zip.append(le16(0)); zip.append(le16(0)); zip.append(le16(0x21)); zip.append(le32(crc))
        zip.append(le32(UInt32(payload.count))); zip.append(le32(UInt32(payload.count)))
        zip.append(le16(UInt16(name.count))); zip.append(le16(0)); zip.append(le16(0))
        zip.append(le16(0)); zip.append(le16(0)); zip.append(le32(0)); zip.append(le32(0))
        zip.append(name)
        let cdSize = zip.count - cdOffset

        zip.append(le32(0x06054b50)); zip.append(le16(0)); zip.append(le16(0)); zip.append(le16(1))
        zip.append(le16(1)); zip.append(le32(UInt32(cdSize))); zip.append(le32(UInt32(cdOffset))); zip.append(le16(0))
        try zip.write(to: dest)
    }

    private static func le16(_ v: UInt16) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
    private static func le32(_ v: UInt32) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }

    /// CRC-32 (IEEE 802.3, reflected, polynomial 0xEDB88320) as used by zip.
    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 { crc = (crc >> 1) ^ (0xEDB8_8320 & (0 &- (crc & 1))) }
        }
        return ~crc
    }

    /// In-memory MDLMesh with one submesh, for index type and topology cases.
    static func mesh(positions: [SIMD3<Float>], indices: [UInt32], indexType: MDLIndexBitDepth,
                     geometry: MDLGeometryType, faceCounts: [UInt8]? = nil) -> MDLMesh {
        let alloc = MDLMeshBufferDataAllocator()
        let flat = positions.flatMap { [$0.x, $0.y, $0.z] }
        let vb = alloc.newBuffer(with: flat.withUnsafeBytes { Data($0) }, type: .vertex)
        let desc = MDLVertexDescriptor()
        desc.attributes[0] = MDLVertexAttribute(name: MDLVertexAttributePosition, format: .float3, offset: 0, bufferIndex: 0)
        desc.layouts[0] = MDLVertexBufferLayout(stride: 12)

        let indexData: Data
        switch indexType {
        case .uInt8: indexData = indices.map { UInt8($0) }.withUnsafeBytes { Data($0) }
        case .uInt16: indexData = indices.map { UInt16($0) }.withUnsafeBytes { Data($0) }
        default: indexData = indices.withUnsafeBytes { Data($0) }
        }
        let ib = alloc.newBuffer(with: indexData, type: .index)
        var topology: MDLSubmeshTopology?
        if let faceCounts {
            let t = MDLSubmeshTopology()
            t.faceTopology = alloc.newBuffer(with: Data(faceCounts), type: .index)
            t.faceCount = faceCounts.count
            topology = t
        }
        let sub = MDLSubmesh(name: "s", indexBuffer: ib, indexCount: indices.count, indexType: indexType,
                             geometryType: geometry, material: nil, topology: topology)
        return MDLMesh(vertexBuffer: vb, vertexCount: positions.count, descriptor: desc, submeshes: [sub])
    }

    static let unitCubeCorners: [SIMD3<Float>] = [
        [0, 0, 0], [0, 0, 1], [0, 1, 0], [0, 1, 1], [1, 0, 0], [1, 0, 1], [1, 1, 0], [1, 1, 1],
    ]
    /// Same face order as UnitFixture.cube (quads).
    static let unitCubeQuads: [UInt32] = [0, 1, 3, 2, 2, 3, 7, 6, 6, 7, 5, 4, 4, 5, 1, 0, 2, 6, 4, 0, 7, 3, 1, 5]
}
