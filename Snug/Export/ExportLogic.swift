import Foundation

/// The shareable things the Export tab can list.
enum ExportKind: Hashable, Sendable {
    case mesh
    case usdz
    case images
}

/// A mesh file that has been written (or found current on disk).
struct PreparedMesh: Equatable, Sendable {
    let url: URL
    let isSTL: Bool
    /// Bounding box in millimetres. nil when the file was found on disk: it is not stored there.
    let sizeMM: SIMD3<Double>?
    let bytes: Int64
}

/// A zip that has been written (or found current on disk).
struct PreparedFile: Equatable, Sendable {
    let url: URL
    let bytes: Int64
}

/// Everything the row list depends on besides the scan itself.
struct ExportState: Equatable, Sendable {
    var mesh: PreparedMesh?
    var usdzBytes: Int64?
    var zip: PreparedFile?
    var preparing: Set<ExportKind> = []
    var errors: [ExportKind: String] = [:]
}

/// One row of the Export tab.
struct ExportRowModel: Identifiable, Equatable, Sendable {
    let kind: ExportKind
    let title: String
    let symbol: String
    let subtitle: String
    /// Secondary note under the row.
    let footnote: String?
    let isPreparing: Bool
    let error: String?

    var id: ExportKind { kind }
}

/// Non-UI logic of the Export tab: which rows exist, their text, and when a prepared file is still current.
enum ExportLogic {
    static let nothingToExport = "Nothing to export yet."
    static let objNote = "STL export unavailable on this device; exported OBJ (millimetres)."

    // MARK: Rows

    static func rows(hasModel: Bool, imageCount: Int, state: ExportState,
                     canExportSTL: Bool = MeshExporter.canExportSTL) -> [ExportRowModel] {
        var rows: [ExportRowModel] = []
        if hasModel {
            let isSTL = state.mesh?.isSTL ?? canExportSTL
            rows.append(ExportRowModel(
                kind: .mesh,
                title: isSTL ? "STL for CAD" : "OBJ for CAD",
                symbol: "cube",
                subtitle: meshSubtitle(state.mesh),
                footnote: state.mesh.map { $0.isSTL ? nil : objNote } ?? nil,
                isPreparing: state.preparing.contains(.mesh),
                error: state.errors[.mesh]))
            rows.append(ExportRowModel(
                kind: .usdz,
                title: "USDZ model",
                symbol: "view.3d",
                subtitle: usdzSubtitle(bytes: state.usdzBytes),
                footnote: nil,
                isPreparing: false,
                error: nil))
        }
        if imageCount > 0 {
            let preparing = state.preparing.contains(.images)
            rows.append(ExportRowModel(
                kind: .images,
                title: "Images for Mac reconstruction",
                symbol: "photo.stack",
                subtitle: imagesSubtitle(count: imageCount, zip: state.zip, isPreparing: preparing),
                footnote: nil,
                isPreparing: preparing,
                error: state.errors[.images]))
        }
        return rows
    }

    /// Every file that can be shared now, in row order. Rows that are not ready are absent.
    static func availableURLs(modelURL: URL, hasModel: Bool, state: ExportState) -> [URL] {
        var urls: [URL] = []
        if hasModel {
            if let mesh = state.mesh { urls.append(mesh.url) }
            urls.append(modelURL)
        }
        if let zip = state.zip { urls.append(zip.url) }
        return urls
    }

    // MARK: Text

    static func fileSize(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    static func sizeText(_ s: SIMD3<Double>) -> String {
        String(format: "%.1f x %.1f x %.1f mm", s.x, s.y, s.z)
    }

    static func meshSubtitle(_ mesh: PreparedMesh?) -> String {
        guard let mesh else { return "Millimetres" }
        if let box = mesh.sizeMM { return "\(sizeText(box)), \(fileSize(mesh.bytes))" }
        return "Millimetres, \(fileSize(mesh.bytes))"
    }

    static func usdzSubtitle(bytes: Int64?) -> String {
        guard let bytes else { return "Original, metres" }
        return "Original, metres, \(fileSize(bytes))"
    }

    static func imagesSubtitle(count: Int, zip: PreparedFile?, isPreparing: Bool) -> String {
        if isPreparing { return "Zipping \(ScanRowInfo.imageCountText(count))" }
        if let zip { return "\(ScanRowInfo.imageCountText(count)), zip, \(fileSize(zip.bytes))" }
        return "\(ScanRowInfo.imageCountText(count)), zip"
    }

    // MARK: Is-current rules

    /// The mesh file is current when it exists and is not older than the model it was made from.
    /// A missing model date means there is nothing to compare against: not current.
    static func isMeshCurrent(meshModified: Date?, modelModified: Date?) -> Bool {
        guard let meshModified, let modelModified else { return false }
        return meshModified >= modelModified
    }

    /// The zip is current when it exists and is not older than the Images folder itself
    /// (files added or removed) nor any file inside it (files replaced).
    static func isZipCurrent(zipModified: Date?, imagesFolderModified: Date?, imageFileModified: [Date]) -> Bool {
        guard let zipModified, let imagesFolderModified else { return false }
        if zipModified < imagesFolderModified { return false }
        return !imageFileModified.contains { $0 > zipModified }
    }
}

/// Reads what already exists on disk. Blocking file access: call off the main actor.
enum ExportDisk {
    struct Found: Sendable {
        var mesh: PreparedMesh?
        var usdzBytes: Int64?
        var zip: PreparedFile?
    }

    static func inspect(scan: Scan, canExportSTL: Bool = MeshExporter.canExportSTL) -> Found {
        var found = Found()
        if scan.hasModel {
            found.usdzBytes = size(of: scan.modelURL)
            let modelDate = modified(scan.modelURL)
            // The format this device would write first, then the other.
            let exts = canExportSTL ? ["stl", "obj"] : ["obj", "stl"]
            for ext in exts {
                let url = scan.exportFolder.appending(path: "\(scan.name)_mm.\(ext)")
                if ExportLogic.isMeshCurrent(meshModified: modified(url), modelModified: modelDate),
                   let bytes = size(of: url) {
                    found.mesh = PreparedMesh(url: url, isSTL: ext == "stl", sizeMM: nil, bytes: bytes)
                    break
                }
            }
        }
        if scan.imageCount > 0 {
            let url = scan.exportFolder.appending(path: "\(scan.name)_Images.zip")
            let files = (try? FileManager.default.contentsOfDirectory(
                at: scan.imagesFolder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            let dates = files.compactMap { modified($0) }
            if ExportLogic.isZipCurrent(zipModified: modified(url), imagesFolderModified: modified(scan.imagesFolder),
                                        imageFileModified: dates),
               let bytes = size(of: url) {
                found.zip = PreparedFile(url: url, bytes: bytes)
            }
        }
        return found
    }

    /// The images zip for Mac reconstruction: the current one on disk, or a newly written one.
    static func imagesZip(scan: Scan) throws -> URL {
        if let current = inspect(scan: scan).zip { return current.url }
        return try MeshExporter.zipFolder(scan.imagesFolder, name: scan.name, directory: scan.exportFolder)
    }

    static func modified(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    static func size(of url: URL) -> Int64? {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value
    }
}
