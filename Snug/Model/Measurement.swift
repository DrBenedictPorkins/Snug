import Foundation
import simd

/// A two-point distance on a model. Points are in viewer world space, metres
/// (the file's metersPerUnit already applied by RealityKit). Distance is in millimetres.
///
/// Named `SnugMeasurement` to avoid Foundation.Measurement.
struct SnugMeasurement: Codable, Identifiable, Hashable, Sendable {
    var id: UUID = UUID()
    var label: String
    var pointA: SIMD3<Float>
    var pointB: SIMD3<Float>
    var distanceMM: Double

    init(id: UUID = UUID(), label: String, pointA: SIMD3<Float>, pointB: SIMD3<Float>) {
        self.id = id
        self.label = label
        self.pointA = pointA
        self.pointB = pointB
        self.distanceMM = SnugMeasurement.distanceMM(pointA, pointB)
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
