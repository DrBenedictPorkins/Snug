import Foundation
import simd

/// A note on a scan: typed or dictated text, optionally pinned to a point on the model.
///
/// `pin` is in viewer world space, metres, like `SnugMeasurement` points. It belongs to the model it was
/// placed on: a rebuild replaces the model, so `ScanRebuild.commit` removes pins and keeps the text.
struct ScanNote: Codable, Identifiable, Hashable, Sendable {
    var id: UUID = UUID()
    var text: String
    var created: Date
    var pin: SIMD3<Float>?

    init(id: UUID = UUID(), text: String, created: Date = Date(), pin: SIMD3<Float>? = nil) {
        self.id = id
        self.text = text
        self.created = created
        self.pin = pin
    }
}

/// notes.json in a scan folder.
enum NoteFile {
    static let fileName = "notes.json"

    static func load(from url: URL) throws -> [ScanNote] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        return try dec.decode([ScanNote].self, from: Data(contentsOf: url))
    }

    static func save(_ items: [ScanNote], to url: URL) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        try enc.encode(items).write(to: url, options: .atomic)
    }

    /// Number of notes with a pin. A missing or unreadable file counts as none.
    static func pinCount(at url: URL) -> Int {
        ((try? load(from: url)) ?? []).filter { $0.pin != nil }.count
    }

    /// Removes every pin and keeps the text. Does nothing when the file is missing.
    static func removePins(at url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        var notes = try load(from: url)
        guard notes.contains(where: { $0.pin != nil }) else { return }
        for i in notes.indices { notes[i].pin = nil }
        try save(notes, to: url)
    }
}
