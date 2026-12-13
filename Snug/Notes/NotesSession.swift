import Foundation
import Observation
import simd

/// State for one scan's Notes tab: the notes in notes.json, the point tapped for the next note, and the
/// selected note. Pins are drawn through the scan's MeasureSession, which owns the viewer.
@MainActor
@Observable
final class NotesSession {
    private(set) var notes: [ScanNote] = []
    /// Point tapped on the model; the next note added is pinned there.
    private(set) var pendingPin: SIMD3<Float>?
    private(set) var selectedID: UUID?
    var error: String?

    @ObservationIgnored private var url: URL?
    @ObservationIgnored private weak var measure: MeasureSession?

    /// Newest first.
    var listed: [ScanNote] { notes.sorted { $0.created > $1.created } }

    /// Loads notes.json once and routes taps on the model (while the Notes tab is shown) here.
    func start(scan: Scan, measure: MeasureSession) {
        self.measure = measure
        measure.onPinTap = { [weak self] p in self?.placePin(p) }
        if url == nil {
            url = scan.notesURL
            do {
                notes = try NoteFile.load(from: scan.notesURL)
            } catch {
                self.error = "notes.json could not be read: \(error.localizedDescription)"
            }
        }
        redraw()
    }

    func placePin(_ point: SIMD3<Float>) {
        pendingPin = point
        selectedID = nil
        redraw()
    }

    func clearPin() {
        pendingPin = nil
        redraw()
    }

    /// Adds a note with the trimmed text, pinned at the pending point if there is one. Empty text adds nothing.
    func add(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let note = ScanNote(text: trimmed, pin: pendingPin)
        notes.append(note)
        pendingPin = nil
        selectedID = note.pin == nil ? nil : note.id
        save()
        redraw()
    }

    func edit(_ id: UUID, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let i = notes.firstIndex(where: { $0.id == id }) else { return }
        notes[i].text = trimmed
        save()
    }

    func delete(_ id: UUID) {
        notes.removeAll { $0.id == id }
        if selectedID == id { selectedID = nil }
        save()
        redraw()
    }

    /// Selecting a pinned note highlights its pin; selecting it again clears the selection.
    func select(_ id: UUID) {
        selectedID = selectedID == id ? nil : id
        redraw()
    }

    /// Pins to draw: every pinned note, and the pending point. The selected note's pin and the pending point
    /// are highlighted.
    var pins: [MeasureSession.Pin] {
        var out = notes.compactMap { n in n.pin.map { MeasureSession.Pin(point: $0, highlighted: n.id == selectedID) } }
        if let pendingPin { out.append(.init(point: pendingPin, highlighted: true)) }
        return out
    }

    private func redraw() {
        measure?.showPins(pins)
    }

    private func save() {
        guard let url else { return }
        do {
            try NoteFile.save(notes, to: url)
            error = nil
        } catch {
            self.error = "notes.json could not be written: \(error.localizedDescription)"
        }
    }
}
