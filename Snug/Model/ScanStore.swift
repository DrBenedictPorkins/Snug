import Foundation
import Observation

/// Lists, creates and deletes scan folders under Documents/Scans.
@MainActor
@Observable
final class ScanStore {
    private(set) var scans: [Scan] = []

    let root: URL

    init(root: URL = URL.documentsDirectory.appending(path: "Scans", directoryHint: .isDirectory)) {
        self.root = root
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        reload()
    }

    /// Newest first.
    func reload() {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        scans = urls.compactMap(Scan.init(folder:)).sorted { $0.date > $1.date }
    }

    /// Creates the folder with Images/ and Checkpoint/.
    func createScan(mode: ScanMode, date: Date = .now) throws -> Scan {
        let folder = root.appending(path: Scan.folderName(date: date, mode: mode), directoryHint: .isDirectory)
        guard let scan = Scan(folder: folder) else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        let fm = FileManager.default
        try fm.createDirectory(at: scan.imagesFolder, withIntermediateDirectories: true)
        try fm.createDirectory(at: scan.checkpointFolder, withIntermediateDirectories: true)
        reload()
        return scan
    }

    func delete(_ scan: Scan) throws {
        try FileManager.default.removeItem(at: scan.folder)
        reload()
    }

    /// Deletes every scan it can; throws the first error after reloading.
    func delete(_ scans: [Scan]) throws {
        var first: Error?
        for scan in scans {
            do { try FileManager.default.removeItem(at: scan.folder) } catch { first = first ?? error }
        }
        reload()
        if let first { throw first }
    }

    /// Reads the scan's scan.json from disk, applies `change`, writes it, reloads.
    func update(_ scan: Scan, _ change: (inout ScanMetadata) -> Void) throws {
        try ScanMetadataFile.update(folder: scan.folder, change)
        reload()
    }

    /// Same change applied to several scans; one reload.
    func update(_ scans: [Scan], _ change: (inout ScanMetadata) -> Void) throws {
        var first: Error?
        for scan in scans {
            do { try ScanMetadataFile.update(folder: scan.folder, change) } catch { first = first ?? error }
        }
        reload()
        if let first { throw first }
    }

    /// The store's current value for a scan (metadata and file status change over time).
    func current(_ scan: Scan) -> Scan { scans.first { $0.id == scan.id } ?? scan }

    /// Distinct project names in use, sorted case-insensitively.
    var projects: [String] {
        Array(Set(scans.compactMap(\.project))).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// Distinct tags in use, sorted case-insensitively.
    var tags: [String] {
        Array(Set(scans.flatMap(\.metadata.tags))).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }
}
