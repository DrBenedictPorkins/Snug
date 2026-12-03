import Foundation
import os

/// The bundled demo scan ("Potted plant" in project "Sample"). Copied into the
/// scans folder once; deleting it does not bring it back.
enum SampleScan {
    static let defaultsKey = "sampleScanInstalled"
    /// Folder name of the scan as captured; keeps its original date.
    static let folderName = "2026-11-26_160054_object"

    /// Bundle resource name -> file name in the scan folder.
    static let files: [(resource: String, ext: String, target: String)] = [
        ("sample-plant", "usdz", "model.usdz"),
        ("sample-plant-scan", "json", ScanMetadataFile.fileName),
        ("sample-plant-measurements", "json", "measurements.json"),
    ]

    private static let log = Logger(subsystem: "com.byteclub.snug", category: "SampleScan")

    /// Installs the sample into `root` unless it was installed before.
    /// Returns true when files were copied. Failures are logged, not shown.
    @discardableResult
    static func installIfNeeded(root: URL, bundle: Bundle = .main, defaults: UserDefaults = .standard) -> Bool {
        guard !defaults.bool(forKey: defaultsKey) else { return false }
        let fm = FileManager.default
        let folder = root.appending(path: folderName, directoryHint: .isDirectory)
        if fm.fileExists(atPath: folder.path) {
            defaults.set(true, forKey: defaultsKey)
            return false
        }
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            for f in files {
                guard let src = bundle.url(forResource: f.resource, withExtension: f.ext) else {
                    throw CocoaError(.fileNoSuchFile, userInfo: [NSFilePathErrorKey: "\(f.resource).\(f.ext)"])
                }
                try fm.copyItem(at: src, to: folder.appending(path: f.target))
            }
            defaults.set(true, forKey: defaultsKey)
            return true
        } catch {
            try? fm.removeItem(at: folder)
            log.error("Sample scan install failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}
