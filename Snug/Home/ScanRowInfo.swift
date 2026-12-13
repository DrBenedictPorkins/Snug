import Foundation

/// Display logic for scan rows. Pure functions so they can be tested.
enum ScanRowInfo {
    enum Action: Hashable, CaseIterable {
        case viewMeasure, reconstruct, reconstructAgain, export, delete
    }

    static func modeText(_ mode: ScanMode) -> String {
        switch mode {
        case .object: "Object"
        case .area: "Area"
        }
    }

    static func modeDescription(_ mode: ScanMode) -> String {
        switch mode {
        case .object: "Walk around a free-standing object."
        case .area: "A surface or part you cannot walk around."
        }
    }

    static func modelStatus(hasModel: Bool) -> String {
        hasModel ? "Model" : "No model"
    }

    static func imageCountText(_ count: Int) -> String {
        count == 1 ? "1 image" : "\(count) images"
    }

    static func dateText(_ date: Date, locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        var style = Date.FormatStyle(date: .abbreviated, time: .shortened)
        style.locale = locale
        style.timeZone = timeZone
        return date.formatted(style)
    }

    /// One-line row summary: mode, image count, model status.
    static func summary(mode: ScanMode, imageCount: Int, hasModel: Bool) -> String {
        [modeText(mode), imageCountText(imageCount), modelStatus(hasModel: hasModel)]
            .joined(separator: " | ")
    }

    /// Actions offered for a scan. Export and delete are always offered.
    static func actions(hasModel: Bool, imageCount: Int) -> [Action] {
        var result: [Action] = []
        if hasModel { result.append(.viewMeasure) }
        if imageCount > 0 { result.append(hasModel ? .reconstructAgain : .reconstruct) }
        result.append(.export)
        result.append(.delete)
        return result
    }

    static func rebuildTitle(_ scan: Scan) -> String {
        "Reconstruct \(scan.name) again?"
    }

    /// States what a rebuild removes.
    static func rebuildMessage(measurementCount: Int, pinCount: Int = 0) -> String {
        let kept = "The photos are kept."
        let pins: String
        switch pinCount {
        case 0: pins = ""
        case 1: pins = " The pin on 1 note is removed; the note text is kept."
        default: pins = " The pins on \(pinCount) notes are removed; the note text is kept."
        }
        switch measurementCount {
        case 0: return "The current model is replaced.\(pins) \(kept)"
        case 1: return "The current model is replaced and its 1 measurement is deleted.\(pins) \(kept)"
        default: return "The current model is replaced and its \(measurementCount) measurements are deleted.\(pins) \(kept)"
        }
    }

    static func deleteTitle(_ scan: Scan) -> String {
        "Delete scan \(scan.name)?"
    }
}
