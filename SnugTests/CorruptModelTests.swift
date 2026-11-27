import XCTest
@testable import Snug

/// A model.usdz that is not a valid USDZ (interrupted write, 1-byte file) must not crash.
final class CorruptModelTests: XCTestCase {
    private func folder(_ bytes: Data) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appending(path: "snug-corrupt-\(UUID().uuidString)")
        let folder = root.appending(path: "2026-11-20_101500_object")
        try FileManager.default.createDirectory(at: folder.appending(path: "Images"), withIntermediateDirectories: true)
        try bytes.write(to: folder.appending(path: "model.usdz"))
        return folder
    }

    @MainActor
    func testOneByteModelDoesNotCrashBackfill() async throws {
        let f = try folder(Data([1]))
        defer { try? FileManager.default.removeItem(at: f.deletingLastPathComponent()) }
        let scan = try XCTUnwrap(Scan(folder: f))
        await ScanPostProcessor.backfill([scan])
        XCTAssertNil(ScanMetadataFile.load(folder: f).metrics)
    }

    @MainActor
    func testGarbageModelDoesNotCrashBackfill() async throws {
        let f = try folder(Data(repeating: 0x41, count: 4096))
        defer { try? FileManager.default.removeItem(at: f.deletingLastPathComponent()) }
        let scan = try XCTUnwrap(Scan(folder: f))
        await ScanPostProcessor.backfill([scan])
        XCTAssertNil(ScanMetadataFile.load(folder: f).metrics)
    }
}
