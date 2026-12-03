import XCTest
import RealityKit
@testable import Snug

final class ReconstructionFailureTests: XCTestCase {
    func testAlignmentFailureExplainsTransparentObjects() {
        for stage in [PhotogrammetrySession.Output.ProcessingStage.preProcessing, .imageAlignment] {
            let text = ReconstructionFailure.message(stage: stage, detail: "raw")
            XCTAssertTrue(text.hasPrefix("Reconstruction failed: the photos could not be aligned."))
            XCTAssertTrue(text.contains("Transparent"))
            XCTAssertTrue(text.contains("Technical detail: raw"))
        }
    }

    func testLaterStageNamesTheStage() {
        XCTAssertEqual(ReconstructionFailure.message(stage: .meshGeneration, detail: "raw"),
                       "Reconstruction failed during generating mesh: raw")
    }

    func testNoStageShowsTheErrorOnly() {
        XCTAssertEqual(ReconstructionFailure.message(stage: nil, detail: "raw"), "Reconstruction failed: raw")
    }
}

final class ReconstructionConfigurationTests: XCTestCase {
    private let folder = URL(fileURLWithPath: "/tmp/checkpoint")

    func testDefaultsAreNormalAndUnordered() {
        let c = ReconstructionModel.configuration(checkpoint: folder, keepSurroundings: false,
                                                  highSensitivity: false, photosInOrder: false)
        XCTAssertEqual(c.featureSensitivity, .normal)
        XCTAssertEqual(c.sampleOrdering, .unordered)
        XCTAssertTrue(c.isObjectMaskingEnabled)
        XCTAssertEqual(c.checkpointDirectory, folder)
    }

    func testEachSwitchSetsItsOwnOption() {
        let a = ReconstructionModel.configuration(checkpoint: folder, keepSurroundings: true,
                                                  highSensitivity: true, photosInOrder: false)
        XCTAssertEqual(a.featureSensitivity, .high)
        XCTAssertEqual(a.sampleOrdering, .unordered)
        XCTAssertFalse(a.isObjectMaskingEnabled)
        let b = ReconstructionModel.configuration(checkpoint: folder, keepSurroundings: true,
                                                  highSensitivity: false, photosInOrder: true)
        XCTAssertEqual(b.featureSensitivity, .normal)
        XCTAssertEqual(b.sampleOrdering, .sequential)
    }
}

final class ScanRebuildTests: XCTestCase {
    private func makeScan() throws -> Scan {
        let root = FileManager.default.temporaryDirectory.appending(path: "Rebuild-\(UUID().uuidString)")
        let folder = root.appending(path: "2026-11-20_101500_object")
        try FileManager.default.createDirectory(at: folder.appending(path: "Images"), withIntermediateDirectories: true)
        try Data("a".utf8).write(to: folder.appending(path: "Images/1.jpg"))
        try Data("old".utf8).write(to: folder.appending(path: "model.usdz"))
        return try XCTUnwrap(Scan(folder: folder))
    }

    func testCommitReplacesModelAndRemovesMeasurementsAndExports() throws {
        let scan = try makeScan()
        let fm = FileManager.default
        try MeasurementFile.save([SnugMeasurement(label: "M1", pointA: [0, 0, 0], pointB: [0.01, 0, 0])],
                                 to: scan.measurementsURL)
        try fm.createDirectory(at: scan.exportFolder, withIntermediateDirectories: true)
        try Data("stl".utf8).write(to: scan.exportFolder.appending(path: "x_mm.stl"))
        try Data("new".utf8).write(to: ScanRebuild.pendingURL(scan))
        XCTAssertEqual(ScanRebuild.measurementCount(scan), 1)

        try ScanRebuild.commit(scan)

        XCTAssertEqual(try Data(contentsOf: scan.modelURL), Data("new".utf8))
        XCTAssertFalse(fm.fileExists(atPath: ScanRebuild.pendingURL(scan).path))
        XCTAssertFalse(fm.fileExists(atPath: scan.measurementsURL.path))
        XCTAssertFalse(fm.fileExists(atPath: scan.exportFolder.path))
        XCTAssertTrue(fm.fileExists(atPath: scan.imagesFolder.appending(path: "1.jpg").path))
        XCTAssertEqual(ScanRebuild.measurementCount(scan), 0)
    }

    func testCommitWithoutANewModelKeepsEverything() throws {
        let scan = try makeScan()
        try MeasurementFile.save([SnugMeasurement(label: "M1", pointA: [0, 0, 0], pointB: [0.01, 0, 0])],
                                 to: scan.measurementsURL)
        XCTAssertThrowsError(try ScanRebuild.commit(scan))
        XCTAssertEqual(try Data(contentsOf: scan.modelURL), Data("old".utf8))
        XCTAssertEqual(ScanRebuild.measurementCount(scan), 1)
    }

    func testWarningStatesWhatIsRemoved() {
        XCTAssertEqual(ScanRowInfo.rebuildMessage(measurementCount: 0), "The current model is replaced. The photos are kept.")
        XCTAssertTrue(ScanRowInfo.rebuildMessage(measurementCount: 1).contains("its 1 measurement is deleted"))
        XCTAssertTrue(ScanRowInfo.rebuildMessage(measurementCount: 3).contains("its 3 measurements are deleted"))
    }
}
