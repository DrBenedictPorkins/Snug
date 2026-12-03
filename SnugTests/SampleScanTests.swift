import Testing
import Foundation
@testable import Snug

@Suite struct SampleScanTests {
    private func tempRoot() -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "SampleScanTests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func freshDefaults() -> UserDefaults {
        let name = "SampleScanTests-\(UUID().uuidString)"
        return UserDefaults(suiteName: name)!
    }

    @Test func installsOnceAsPottedPlantInSample() throws {
        let root = tempRoot(), defaults = freshDefaults()
        #expect(SampleScan.installIfNeeded(root: root, bundle: .main, defaults: defaults))
        let scan = try #require(Scan(folder: root.appending(path: SampleScan.folderName, directoryHint: .isDirectory)))
        #expect(scan.hasModel)
        #expect(scan.title == "Potted plant")
        #expect(scan.project == "Sample")
        #expect(scan.metadata.metrics?.heightMM ?? 0 > 250)
        #expect(FileManager.default.fileExists(atPath: scan.measurementsURL.path))
    }

    @Test func deletedSampleDoesNotReturn() throws {
        let root = tempRoot(), defaults = freshDefaults()
        #expect(SampleScan.installIfNeeded(root: root, bundle: .main, defaults: defaults))
        try FileManager.default.removeItem(at: root.appending(path: SampleScan.folderName))
        #expect(!SampleScan.installIfNeeded(root: root, bundle: .main, defaults: defaults))
        #expect(!FileManager.default.fileExists(atPath: root.appending(path: SampleScan.folderName).path))
    }

    @Test func missingResourceLeavesNoFolderAndRetries() {
        let root = tempRoot(), defaults = freshDefaults()
        let empty = Bundle(for: BundleMarker.self)
        #expect(!SampleScan.installIfNeeded(root: root, bundle: empty, defaults: defaults))
        #expect(!FileManager.default.fileExists(atPath: root.appending(path: SampleScan.folderName).path))
        #expect(!defaults.bool(forKey: SampleScan.defaultsKey))
    }
}

private final class BundleMarker {}
