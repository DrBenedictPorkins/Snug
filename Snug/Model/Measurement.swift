import Foundation
import simd

/// A distance on a model. Points are in viewer world space, metres
/// (the file's metersPerUnit already applied by RealityKit). Distance is in millimetres.
///
/// Two kinds:
/// - `.points`: two tapped points; `distanceMM` is the straight distance between them.
/// - `.faces`: two fitted flat faces (see `FaceToFace`). `pointA` is face A's centroid,
///   `pointB` its perpendicular foot on face B's plane (the line to draw), and
///   `distanceMM` is the reported face-to-face distance, the mean of the two
///   centroid-to-plane distances. It can differ from |pointB - pointA| by up to half
///   the spread when the faces are not parallel. Details are in `faces`.
///
/// Files written before `kind` existed decode as `.points` with `faces` nil.
///
/// Named `SnugMeasurement` to avoid Foundation.Measurement.
struct SnugMeasurement: Codable, Identifiable, Hashable, Sendable {
    enum Kind: String, Codable, Sendable { case points, faces }

    /// Face-to-face details. Normals are unit vectors in world space; lengths in mm,
    /// areas in mm2, angle in degrees.
    struct FacePair: Codable, Hashable, Sendable {
        var normalA: SIMD3<Float>
        var normalB: SIMD3<Float>
        var angleDegrees: Double
        var spreadMM: Double
        var rmsAMM: Double
        var rmsBMM: Double
        var areaAMM2: Double
        var areaBMM2: Double

        enum CodingKeys: String, CodingKey {
            case normalA, normalB
            case angleDegrees = "angleDeg"
            case spreadMM
            case rmsAMM = "rmsA_MM", rmsBMM = "rmsB_MM"
            case areaAMM2 = "areaA_MM2", areaBMM2 = "areaB_MM2"
        }
    }

    var id: UUID = UUID()
    var label: String
    var pointA: SIMD3<Float>
    var pointB: SIMD3<Float>
    var distanceMM: Double
    var kind: Kind = .points
    /// Set only for `.faces`.
    var faces: FacePair?

    init(id: UUID = UUID(), label: String, pointA: SIMD3<Float>, pointB: SIMD3<Float>) {
        self.id = id
        self.label = label
        self.pointA = pointA
        self.pointB = pointB
        self.distanceMM = SnugMeasurement.distanceMM(pointA, pointB)
    }

    /// A face-to-face measurement from a computed result.
    init(id: UUID = UUID(), label: String, faceToFace r: FaceToFace) {
        self.id = id
        self.label = label
        self.pointA = SIMD3<Float>(r.endA)
        self.pointB = SIMD3<Float>(r.endB)
        self.distanceMM = r.distanceMM
        self.kind = .faces
        self.faces = FacePair(normalA: SIMD3<Float>(r.a.plane.normal), normalB: SIMD3<Float>(r.b.plane.normal),
                              angleDegrees: r.angleDegrees, spreadMM: r.spreadMM,
                              rmsAMM: r.a.rmsMM, rmsBMM: r.b.rmsMM,
                              areaAMM2: r.a.areaMM2, areaBMM2: r.b.areaMM2)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        label = try c.decode(String.self, forKey: .label)
        pointA = try c.decode(SIMD3<Float>.self, forKey: .pointA)
        pointB = try c.decode(SIMD3<Float>.self, forKey: .pointB)
        distanceMM = try c.decode(Double.self, forKey: .distanceMM)
        kind = try c.decodeIfPresent(Kind.self, forKey: .kind) ?? .points
        faces = try c.decodeIfPresent(FacePair.self, forKey: .faces)
    }

    /// Computed in Double to keep 0.1 mm resolution.
    static func distanceMM(_ a: SIMD3<Float>, _ b: SIMD3<Float>) -> Double {
        let d = SIMD3<Double>(b) - SIMD3<Double>(a)
        return (d * d).sum().squareRoot() * 1000
    }
}

/// measurements.json in a scan folder.
enum MeasurementFile {
    static func load(from url: URL) throws -> [SnugMeasurement] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try JSONDecoder().decode([SnugMeasurement].self, from: Data(contentsOf: url))
    }

    static func save(_ items: [SnugMeasurement], to url: URL) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(items).write(to: url, options: .atomic)
    }
}
