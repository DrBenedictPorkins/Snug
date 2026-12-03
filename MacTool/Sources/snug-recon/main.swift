import Foundation
import ModelIO
import RealityKit
import SnugMesh

func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write(Data("snug-recon: \(message)\n".utf8))
    exit(code)
}

func log(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

let options: ReconOptions
do {
    options = try parseArguments(Array(CommandLine.arguments.dropFirst()))
} catch ParseError.helpRequested {
    print(usageText)
    exit(0)
} catch {
    FileHandle.standardError.write(Data("snug-recon: \(error)\n\n\(usageText)\n".utf8))
    exit(2)
}

let fm = FileManager.default
var inputURL = URL(fileURLWithPath: options.input).standardizedFileURL
var tempDir: URL?
defer { if let t = tempDir { try? fm.removeItem(at: t) } }

var isDir: ObjCBool = false
guard fm.fileExists(atPath: inputURL.path, isDirectory: &isDir) else { fail("input not found: \(inputURL.path)") }

func hasImages(_ dir: URL) -> Bool {
    let exts: Set<String> = ["heic", "heif", "jpg", "jpeg", "png", "tif", "tiff"]
    let items = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
    return items.contains { exts.contains($0.pathExtension.lowercased()) }
}

func findImageFolder(_ root: URL) -> URL? {
    if hasImages(root) { return root }
    guard let e = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                options: [.skipsHiddenFiles]) else { return nil }
    var best: URL?
    for case let u as URL in e {
        if (try? u.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
           u.pathComponents.contains("__MACOSX") == false, hasImages(u) {
            if best == nil || u.pathComponents.count < best!.pathComponents.count { best = u }
        }
    }
    return best
}

if !isDir.boolValue {
    guard inputURL.pathExtension.lowercased() == "zip" else { fail("input is a file but not a .zip: \(inputURL.path)") }
    let t = fm.temporaryDirectory.appendingPathComponent("snug-recon-\(UUID().uuidString)")
    try fm.createDirectory(at: t, withIntermediateDirectories: true)
    tempDir = t
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
    p.arguments = ["-x", "-k", inputURL.path, t.path]
    try p.run()
    p.waitUntilExit()
    guard p.terminationStatus == 0 else { fail("ditto failed to unzip \(inputURL.path) (status \(p.terminationStatus))") }
    inputURL = t
}

guard let imageFolder = findImageFolder(inputURL) else { fail("no images found in \(inputURL.path)") }

let outDir = URL(fileURLWithPath: options.outputDirectory ?? "snug-recon-out").standardizedFileURL
try fm.createDirectory(at: outDir, withIntermediateDirectories: true)
let detailName = options.detail.rawValue
let usdzURL = outDir.appendingPathComponent("model_\(detailName).usdz")
let stlURL = outDir.appendingPathComponent("model_\(detailName)_mm.stl")
try? fm.removeItem(at: usdzURL)

let detail: PhotogrammetrySession.Request.Detail = switch options.detail {
case .preview: .preview
case .reduced: .reduced
case .medium: .medium
case .full: .full
case .raw: .raw
}

var config = PhotogrammetrySession.Configuration()
config.sampleOrdering = options.ordering == .sequential ? .sequential : .unordered
config.featureSensitivity = options.sensitivity == .high ? .high : .normal
config.isObjectMaskingEnabled = !options.keepSurroundings

log("images: \(imageFolder.path)")
log("detail: \(detailName), ordering: \(options.ordering.rawValue), sensitivity: \(options.sensitivity.rawValue), keep surroundings: \(options.keepSurroundings)")

let session: PhotogrammetrySession
do {
    session = try PhotogrammetrySession(input: imageFolder, configuration: config)
} catch {
    fail("could not create session: \(error)")
}

func printProgress(_ fraction: Double, eta: TimeInterval?) {
    var line = String(format: "\rprogress: %5.1f%%", fraction * 100)
    if let eta, eta.isFinite, eta > 0 {
        line += String(format: "  ETA %d:%02d", Int(eta) / 60, Int(eta) % 60)
    }
    line += "   "
    FileHandle.standardError.write(Data(line.utf8))
}

let started = Date()
nonisolated(unsafe) var lastFraction = 0.0
let outputTask = Task { () -> Bool in
    do {
        for try await output in session.outputs {
            switch output {
            case .requestProgress(_, let fraction):
                lastFraction = fraction; printProgress(fraction, eta: nil)
            case .requestProgressInfo(_, let info):
                printProgress(lastFraction, eta: info.estimatedRemainingTime)
            case .inputComplete:
                log("input loaded")
            case .invalidSample(let id, let reason):
                log("\ninvalid sample \(id): \(reason)")
            case .skippedSample(let id):
                log("\nskipped sample \(id)")
            case .automaticDownsampling:
                log("\nautomatic downsampling applied")
            case .requestError(_, let error):
                log("")
                fail("reconstruction request failed: \(error)")
            case .requestComplete:
                log("\nreconstruction complete in \(Int(Date().timeIntervalSince(started))) s")
                return true
            case .processingComplete:
                return true
            case .stitchingIncomplete:
                log("\nstitching incomplete: some images could not be joined")
            case .processingCancelled:
                fail("processing cancelled")
            @unknown default:
                break
            }
        }
    } catch {
        log("")
        fail("session error: \(error)")
    }
    return false
}

do {
    try session.process(requests: [.modelFile(url: usdzURL, detail: detail)])
} catch {
    fail("could not start processing: \(error)")
}

let finished = await outputTask.value
guard finished, fm.fileExists(atPath: usdzURL.path) else { fail("no model was written to \(usdzURL.path)") }
print("wrote \(usdzURL.path)")

do {
    let asset = MDLAsset(url: usdzURL)
    asset.loadTextures()
    // ModelIO ignores the USD metersPerUnit; take it from RealityKit.
    let mpu = try await MeshExport.metersPerUnit(of: usdzURL)
    let result = try MeshExport.exportMillimetres(asset: asset, destination: stlURL, scale: 1000 * mpu)
    if result.usedFallback { print("STL export unavailable; wrote OBJ instead") }
    print("wrote \(result.url.path)")
    print("bounding box: \(result.bounds.summary)")
} catch {
    fail("mm export failed: \(error)")
}
