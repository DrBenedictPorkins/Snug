import Foundation

/// Capture mode chosen on the start screen. Raw value is the folder-name suffix.
enum ScanMode: String, Codable, CaseIterable, Sendable {
    /// startDetecting -> bounding box -> startCapturing.
    case object
    /// Straight to startCapturing. Walls, brackets in place.
    case area
}

/// One scan folder: Documents/Scans/<yyyy-MM-dd_HHmmss>_<mode>/
///
/// The folder is the source of truth. Nothing about a scan is stored elsewhere.
struct Scan: Identifiable, Hashable, Sendable {
    let folder: URL
    let date: Date
    let mode: ScanMode

    var id: URL { folder }
    var name: String { folder.lastPathComponent }

    var imagesFolder: URL { folder.appending(path: "Images", directoryHint: .isDirectory) }
    var checkpointFolder: URL { folder.appending(path: "Checkpoint", directoryHint: .isDirectory) }
    /// Reconstructed model, metres (USDZ convention).
    var modelURL: URL { folder.appending(path: "model.usdz") }
    var measurementsURL: URL { folder.appending(path: "measurements.json") }
    /// Export output (STL/OBJ, zip) is written here and overwritten on each export.
    var exportFolder: URL { folder.appending(path: "Export", directoryHint: .isDirectory) }

    /// Read from disk when the Scan is created (ScanStore.reload). Stored, not
    /// computed, so a change on disk changes the value and SwiftUI redraws rows.
    let hasModel: Bool
    let imageCount: Int

    static let folderDateFormat = "yyyy-MM-dd_HHmmss"

    static func folderName(date: Date, mode: ScanMode) -> String {
        "\(dateFormatter.string(from: date))_\(mode.rawValue)"
    }

    /// Parses `<yyyy-MM-dd_HHmmss>_<mode>`. Returns nil for any other folder.
    init?(folder: URL) {
        let name = folder.lastPathComponent
        guard let split = name.lastIndex(of: "_") else { return nil }
        let datePart = String(name[..<split])
        let modePart = String(name[name.index(after: split)...])
        guard let mode = ScanMode(rawValue: modePart),
              let date = Scan.dateFormatter.date(from: datePart) else { return nil }
        self.folder = folder
        self.date = date
        self.mode = mode
        let fm = FileManager.default
        self.hasModel = fm.fileExists(atPath: folder.appending(path: "model.usdz").path)
        self.imageCount = (try? fm.contentsOfDirectory(
            atPath: folder.appending(path: "Images", directoryHint: .isDirectory).path).count) ?? 0
    }

    static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = folderDateFormat
        return f
    }()
}
