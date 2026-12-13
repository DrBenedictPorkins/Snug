import Foundation

/// One row of the gallery: a project's scans, or the scans with no project.
struct GallerySection: Identifiable, Hashable, Sendable {
    /// nil = Unfiled.
    let project: String?
    /// Newest first.
    let scans: [Scan]

    var id: String { project.map { "project:" + $0 } ?? "unfiled" }
    var title: String { project ?? GalleryLogic.unfiledTitle }
    var countText: String { GalleryLogic.scanCountText(scans.count) }
}

/// Second line of a gallery card.
enum CardSubtitle: Equatable, Sendable {
    /// "W x D x H mm"
    case size(String)
    /// Has images, no model.
    case notReconstructed
    /// No model and no images.
    case noImages
    /// Has a model but no stored metrics.
    case none

    var text: String? {
        switch self {
        case .size(let s): s
        case .notReconstructed: "Not reconstructed"
        case .noImages: "No images"
        case .none: nil
        }
    }
}

/// Pure logic behind the gallery. No UI, no disk access.
enum GalleryLogic {
    static let unfiledTitle = "Unfiled"

    // MARK: Sections

    /// One section per project sorted case-insensitively, then Unfiled (only when
    /// it has scans). Scans inside a section are newest first. Empty sections are omitted.
    static func sections(_ scans: [Scan]) -> [GallerySection] {
        let newestFirst = scans.sorted { $0.date > $1.date }
        var byProject: [String: [Scan]] = [:]
        var unfiled: [Scan] = []
        for scan in newestFirst {
            if let p = scan.project { byProject[p, default: []].append(scan) } else { unfiled.append(scan) }
        }
        let names = byProject.keys.sorted {
            let c = $0.localizedCaseInsensitiveCompare($1)
            return c == .orderedSame ? $0 < $1 : c == .orderedAscending
        }
        var result = names.map { GallerySection(project: $0, scans: byProject[$0] ?? []) }
        if !unfiled.isEmpty { result.append(GallerySection(project: nil, scans: unfiled)) }
        return result
    }

    static func scanCountText(_ count: Int) -> String {
        count == 1 ? "1 scan" : "\(count) scans"
    }

    // MARK: Search

    /// Case-insensitive match on title, project name and tags. A blank query matches everything.
    static func matches(title: String, project: String?, tags: [String], query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return true }
        if title.localizedCaseInsensitiveContains(q) { return true }
        if let project, project.localizedCaseInsensitiveContains(q) { return true }
        return tags.contains { $0.localizedCaseInsensitiveContains(q) }
    }

    static func filter(_ scans: [Scan], query: String) -> [Scan] {
        scans.filter { matches(title: $0.title, project: $0.project, tags: $0.metadata.tags, query: query) }
    }

    // MARK: Card text

    /// Whole millimetres, order width x depth x height.
    static func sizeText(_ metrics: MeshMetrics) -> String {
        let w = Int(metrics.widthMM.rounded())
        let d = Int(metrics.depthMM.rounded())
        let h = Int(metrics.heightMM.rounded())
        return "\(w) x \(d) x \(h) mm"
    }

    static func subtitle(metrics: MeshMetrics?, hasModel: Bool, imageCount: Int) -> CardSubtitle {
        if let metrics { return .size(sizeText(metrics)) }
        if !hasModel { return imageCount > 0 ? .notReconstructed : .noImages }
        return .none
    }

    static func subtitle(for scan: Scan) -> CardSubtitle {
        subtitle(metrics: scan.metadata.metrics, hasModel: scan.hasModel, imageCount: scan.imageCount)
    }

    static func qualityText(_ verdict: ScanQuality.Verdict) -> String {
        switch verdict {
        case .good: "Quality: good"
        case .check: "Quality: check"
        case .poor: "Quality: poor"
        }
    }

    // MARK: Delete

    static func deleteTitle(count: Int) -> String {
        count == 1 ? "Delete 1 scan?" : "Delete \(count) scans?"
    }

    static let deleteMessage = "The images, model, measurements and notes are removed from this iPhone."

    // MARK: Project and tag edits

    /// Trimmed name; nil when blank (the scan becomes Unfiled / unnamed).
    static func normalized(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? nil : t
    }

    /// True when every scan has the tag. False for an empty list.
    static func allHave(tag: String, in scans: [Scan]) -> Bool {
        !scans.isEmpty && scans.allSatisfy { $0.metadata.tags.contains(tag) }
    }

    /// True when every scan is in the project (nil = Unfiled). False for an empty list.
    static func allIn(project: String?, scans: [Scan]) -> Bool {
        !scans.isEmpty && scans.allSatisfy { $0.project == project }
    }

    /// What toggling a tag applies to the whole selection: removal when every
    /// scan has it, otherwise addition to all.
    static func toggledPresence(of tag: String, in scans: [Scan]) -> Bool {
        !allHave(tag: tag, in: scans)
    }

    /// `tags` with `tag` present or absent. Order of the other tags is kept; no duplicates.
    static func setting(_ tag: String, present: Bool, in tags: [String]) -> [String] {
        if !present { return tags.filter { $0 != tag } }
        return tags.contains(tag) ? tags : tags + [tag]
    }

    /// Tags offered in the tag sheet: everything in use plus tags seen earlier in the sheet.
    static func offeredTags(inUse: [String], seen: Set<String>) -> [String] {
        Array(Set(inUse).union(seen)).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    // MARK: Selection

    static func selectionTitle(count: Int) -> String { "\(count) selected" }

    /// Adds the section's ids, or removes them when all are already selected.
    static func toggledSelection(_ selection: Set<URL>, section ids: [URL]) -> Set<URL> {
        let all = Set(ids)
        if !all.isEmpty, all.isSubset(of: selection) { return selection.subtracting(all) }
        return selection.union(all)
    }
}
