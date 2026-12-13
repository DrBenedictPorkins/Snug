import XCTest
@testable import Snug

/// Notes: notes.json, pins, tap routing on the Notes tab, rebuild behaviour, dictation text joining.
@MainActor
final class NotesTests: XCTestCase {
    nonisolated(unsafe) private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appending(path: "NotesTests-\(UUID().uuidString)/2026-12-12_120000_object", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder.deletingLastPathComponent())
    }

    private func scan() throws -> Scan { try XCTUnwrap(Scan(folder: folder)) }

    func testFileRoundTripKeepsTextDateAndPin() throws {
        let url = try scan().notesURL
        XCTAssertEqual(url.lastPathComponent, "notes.json")
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let notes = [ScanNote(text: "Hole is M4", created: date, pin: [0.01, 0.02, 0.03]),
                     ScanNote(text: "Unpinned", created: date)]
        try NoteFile.save(notes, to: url)
        XCTAssertEqual(try NoteFile.load(from: url), notes)
    }

    func testMissingFileLoadsEmpty() throws {
        XCTAssertEqual(try NoteFile.load(from: try scan().notesURL), [])
        XCTAssertEqual(NoteFile.pinCount(at: try scan().notesURL), 0)
    }

    func testAddSavesAndPinsToPendingPoint() throws {
        let s = try scan()
        let notes = NotesSession()
        notes.start(scan: s, measure: MeasureSession())
        notes.placePin([0.1, 0.2, 0.3])
        notes.add("  pinned note  ")
        notes.add("plain note")
        notes.add("   ")
        let saved = try NoteFile.load(from: s.notesURL)
        XCTAssertEqual(saved.map(\.text), ["pinned note", "plain note"])
        XCTAssertEqual(saved[0].pin, [0.1, 0.2, 0.3])
        XCTAssertNil(saved[1].pin)
        XCTAssertNil(notes.pendingPin)
    }

    func testEditAndDelete() throws {
        let s = try scan()
        let notes = NotesSession()
        notes.start(scan: s, measure: MeasureSession())
        notes.add("first")
        let id = try XCTUnwrap(notes.notes.first?.id)
        notes.edit(id, text: "changed")
        XCTAssertEqual(try NoteFile.load(from: s.notesURL).map(\.text), ["changed"])
        notes.edit(id, text: "  ")
        XCTAssertEqual(notes.notes.first?.text, "changed")
        notes.delete(id)
        XCTAssertEqual(try NoteFile.load(from: s.notesURL), [])
    }

    func testListedIsNewestFirst() throws {
        let s = try scan()
        try NoteFile.save([ScanNote(text: "old", created: Date(timeIntervalSince1970: 1)),
                           ScanNote(text: "new", created: Date(timeIntervalSince1970: 2))], to: s.notesURL)
        let notes = NotesSession()
        notes.start(scan: s, measure: MeasureSession())
        XCTAssertEqual(notes.listed.map(\.text), ["new", "old"])
    }

    /// On the Notes tab a tap on the model places a pin and does not measure.
    func testTapOnNotesTabPlacesPinNotMeasurement() throws {
        let measure = MeasureSession()
        let notes = NotesSession()
        notes.start(scan: try scan(), measure: measure)
        measure.measuringActive = false
        measure.pinsActive = true
        measure.pick([0.5, 0.5, 0.5])
        XCTAssertEqual(notes.pendingPin, [0.5, 0.5, 0.5])
        XCTAssertNil(measure.pending)
        XCTAssertTrue(measure.measurements.isEmpty)
    }

    /// Off the Notes tab a tap does not place a pin.
    func testTapOffNotesTabDoesNotPlacePin() throws {
        let measure = MeasureSession()
        let notes = NotesSession()
        notes.start(scan: try scan(), measure: measure)
        measure.pick([0.5, 0.5, 0.5])   // Measurements tab: measuring
        XCTAssertNil(notes.pendingPin)
        XCTAssertNotNil(measure.pending)
        measure.measuringActive = false   // Size or Export tab
        measure.pick([0.5, 0.5, 0.5])
        XCTAssertNil(notes.pendingPin)
    }

    /// Notes tab: tap on, hold off. Measurements tab: both on. Other tabs: both off.
    func testPlacementRecognisersPerTab() {
        let measure = MeasureSession()
        let viewer = measure.viewer
        measure.measuringActive = false
        measure.pinsActive = true
        XCTAssertTrue(viewer.isTapEnabled)
        XCTAssertFalse(viewer.isMeasuringEnabled)
        measure.pinsActive = false
        XCTAssertFalse(viewer.isTapEnabled)
        measure.measuringActive = true
        XCTAssertTrue(viewer.isMeasuringEnabled)
    }

    /// Pins are shown only on the Notes tab, and every one goes when the list empties.
    func testPinsShownOnlyOnNotesTab() throws {
        let measure = MeasureSession()
        let notes = NotesSession()
        notes.start(scan: try scan(), measure: measure)
        notes.placePin([0, 0, 0])
        notes.add("a")
        notes.placePin([0.01, 0, 0])
        XCTAssertEqual(measure.visiblePins.count, 0)
        measure.pinsActive = true
        XCTAssertEqual(measure.visiblePins.count, 2)
        measure.pinsActive = false
        XCTAssertEqual(measure.visiblePins.count, 0)
        XCTAssertEqual(measure.pinMarks, [])
        measure.pinsActive = true
        notes.clearPin()
        notes.delete(try XCTUnwrap(notes.notes.first?.id))
        XCTAssertEqual(measure.visiblePins.count, 0)
        XCTAssertEqual(measure.pinMarks, [])
    }

    /// Pins are not drawn as measurement markers: the measurement overlay stays empty on the Notes tab.
    func testPinsAreNotMeasurementMarkers() throws {
        let measure = MeasureSession()
        let viewer = measure.viewer
        let notes = NotesSession()
        notes.start(scan: try scan(), measure: measure)
        measure.measuringActive = false
        measure.pinsActive = true
        notes.placePin([0, 0, 0])
        XCTAssertEqual(viewer.markerEntityCount, 0)
    }

    func testSelectHighlightsPin() throws {
        let notes = NotesSession()
        notes.start(scan: try scan(), measure: MeasureSession())
        notes.placePin([0, 0, 0])
        notes.add("a")
        let id = try XCTUnwrap(notes.notes.first?.id)
        XCTAssertEqual(notes.pins, [.init(point: [0, 0, 0], highlighted: true)])
        notes.select(id)
        XCTAssertEqual(notes.pins, [.init(point: [0, 0, 0], highlighted: false)])
    }

    /// A rebuild replaces the model, so pins no longer match it: they are removed and the text is kept.
    func testRebuildRemovesPinsKeepsText() throws {
        let s = try scan()
        try Data("old".utf8).write(to: s.modelURL)
        try Data("new".utf8).write(to: ScanRebuild.pendingURL(s))
        try NoteFile.save([ScanNote(text: "pinned", pin: [1, 2, 3]), ScanNote(text: "plain")], to: s.notesURL)
        XCTAssertEqual(ScanRebuild.pinCount(s), 1)
        try ScanRebuild.commit(s)
        let after = try NoteFile.load(from: s.notesURL)
        XCTAssertEqual(after.map(\.text), ["pinned", "plain"])
        XCTAssertTrue(after.allSatisfy { $0.pin == nil })
    }

    func testRebuildMessageNamesPins() {
        XCTAssertEqual(ScanRowInfo.rebuildMessage(measurementCount: 0, pinCount: 0),
                       "The current model is replaced. The photos are kept.")
        XCTAssertTrue(ScanRowInfo.rebuildMessage(measurementCount: 2, pinCount: 1)
            .contains("The pin on 1 note is removed; the note text is kept."))
        XCTAssertTrue(ScanRowInfo.rebuildMessage(measurementCount: 0, pinCount: 3)
            .contains("The pins on 3 notes are removed"))
    }

    func testDictationJoin() {
        XCTAssertEqual(DictationText.join("", "hello"), "hello")
        XCTAssertEqual(DictationText.join("Hole", "is M4"), "Hole is M4")
        XCTAssertEqual(DictationText.join("Hole ", "is M4"), "Hole is M4")
        XCTAssertEqual(DictationText.join("Hole", "  "), "Hole")
    }

    func testViewerHasNotesTab() {
        XCTAssertEqual(ViewerTab.allCases, [.size, .measurements, .notes, .export])
        XCTAssertEqual(ViewerTab.notes.title, "Notes")
    }
}
