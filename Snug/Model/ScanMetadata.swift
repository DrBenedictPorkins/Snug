import Foundation
import simd

/// scan.json in a scan folder: everything about a scan that is not derivable
/// from the folder name or the files in it. Every field is optional on disk so
/// older files and files written by later versions both load.
struct ScanMetadata: Codable, Hashable, Sendable {
    /// Display name. nil or empty: the scan is shown by its date.
    var name: String?
    /// Project name. nil or empty: the scan is listed under "Unfiled".
    var project: String?
    var tags: [String] = []
    /// Written after reconstruction (ScanPostProcessor).
    var metrics: MeshMetrics?
    var reconstruction: ReconstructionStats?
    var quality: ScanQuality?
    /// Style version of thumbnail.png (ScanThumbnail.styleVersion when it was rendered).
    /// nil or a different value: the thumbnail is re-rendered.
    var thumbnailStyle: Int?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        project = try c.decodeIfPresent(String.self, forKey: .project)
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        metrics = try c.decodeIfPresent(MeshMetrics.self, forKey: .metrics)
        reconstruction = try c.decodeIfPresent(ReconstructionStats.self, forKey: .reconstruction)
        quality = try c.decodeIfPresent(ScanQuality.self, forKey: .quality)
        thumbnailStyle = try c.decodeIfPresent(Int.self, forKey: .thumbnailStyle)
    }
}

/// Geometry of the reconstructed model. Millimetres; USD axes (Y up).
struct MeshMetrics: Codable, Hashable, Sendable {
    /// Bounding-box extent along X.
    var widthMM: Double
    /// Bounding-box extent along Y (up).
    var heightMM: Double
    /// Bounding-box extent along Z.
    var depthMM: Double
    var surfaceCM2: Double
    /// nil when the mesh is not closed; a volume is then not defined.
    var volumeCM3: Double?
    var triangles: Int
}

/// What the PhotogrammetrySession reported for the last reconstruction.
struct ReconstructionStats: Codable, Hashable, Sendable {
    /// Images in Images/ when reconstruction started.
    var shotsTaken: Int
    /// Samples with a pose in the `.poses` result. nil if that request did not return.
    var shotsUsed: Int?
    var skippedSamples: Int
    var invalidSamples: Int
    var stitchingIncomplete: Bool
    var automaticDownsampling: Bool
    /// Points in the `.pointCloud` result. nil if that request did not return.
    var sparsePoints: Int?
    var keepSurroundings: Bool
}

struct ScanQuality: Codable, Hashable, Sendable {
    enum Verdict: String, Codable, Sendable { case good, check, poor }
    var verdict: Verdict
    /// Plain sentences, one per cause. Empty for `good`.
    var reasons: [String]
}

/// Reads and writes scan.json. Not actor-bound: post-processing calls it off the main actor.
enum ScanMetadataFile {
    static let fileName = "scan.json"

    static func url(in folder: URL) -> URL { folder.appending(path: fileName) }

    /// A missing or unreadable file loads as empty metadata.
    static func load(folder: URL) -> ScanMetadata {
        guard let data = try? Data(contentsOf: url(in: folder)),
              let value = try? JSONDecoder().decode(ScanMetadata.self, from: data) else {
            return ScanMetadata()
        }
        return value
    }

    static func save(_ metadata: ScanMetadata, folder: URL) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(metadata).write(to: url(in: folder), options: .atomic)
    }

    /// Read, change, write. Callers on the main actor should prefer ScanStore.update.
    static func update(folder: URL, _ change: (inout ScanMetadata) -> Void) throws {
        var m = load(folder: folder)
        change(&m)
        try save(m, folder: folder)
    }
}
