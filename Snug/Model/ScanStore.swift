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
}
