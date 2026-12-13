import Foundation
import Observation
import RealityKit
import os

/// Drives one PhotogrammetrySession for a scan.
///
/// Three requests run together: `.modelFile` (the model), `.poses` (shots used)
/// and `.pointCloud` (sparse point count). Only the model request decides success:
/// an error on `.poses` or `.pointCloud` is logged and the stat is left nil.
/// Progress shown to the person is the model request's progress.
@MainActor
@Observable
final class ReconstructionModel {
    enum Phase: Equatable {
        case idle
        case running
        /// Model written; metrics, quality and thumbnail are being computed.
        case finishing
        case complete
        case failed(String)
        case cancelled
    }

    private(set) var phase: Phase = .idle
    private(set) var fraction: Double = 0
    private(set) var remaining: TimeInterval?
    private(set) var stageName: String?
    /// Last stage the model request reported; decides the wording of a failure.
    private var lastStage: PhotogrammetrySession.Output.ProcessingStage?

    private var session: PhotogrammetrySession?
    private var runTask: Task<Void, Never>?
    private var collector = ReconstructionStatsCollector(shotsTaken: 0, keepSurroundings: false)

    private static let log = Logger(subsystem: "com.byteclub.snug", category: "Reconstruction")

    /// - Parameter keepSurroundings: false masks out everything but the object
    ///   (PhotogrammetrySession default); true keeps the surface and surroundings.
    /// - Parameter highSensitivity: searches harder for matching detail between photos.
    /// - Parameter photosInOrder: tells the session that neighbouring files are neighbouring camera positions.
    func start(scan: Scan, keepSurroundings: Bool, highSensitivity: Bool = false, photosInOrder: Bool = false) {
        guard phase == .idle || phase == .cancelled || isFailed else { return }
        phase = .running
        fraction = 0
        remaining = nil
        stageName = nil
        lastStage = nil

        let images = scan.imagesFolder
        let checkpoint = scan.checkpointFolder
        // A scan that already has a model is rebuilt beside it; the old model stays until the new one exists.
        let rebuilding = scan.hasModel
        let output = rebuilding ? ScanRebuild.pendingURL(scan) : scan.modelURL
        try? FileManager.default.removeItem(at: ScanRebuild.pendingURL(scan))
        collector = ReconstructionStatsCollector(shotsTaken: Self.imageCount(images), keepSurroundings: keepSurroundings)

        runTask = Task { [weak self] in
            do {
                let configuration = Self.configuration(checkpoint: checkpoint, keepSurroundings: keepSurroundings,
                                                       highSensitivity: highSensitivity, photosInOrder: photosInOrder)
                Self.log.info("Starting: sensitivity \(highSensitivity ? "high" : "normal", privacy: .public), ordering \(photosInOrder ? "sequential" : "unordered", privacy: .public)")
                let session = try PhotogrammetrySession(input: images, configuration: configuration)
                self?.session = session
                try session.process(requests: [
                    .modelFile(url: output, detail: .reduced),
                    .poses,
                    .pointCloud,
                ])
                for try await event in session.outputs {
                    guard let self else { return }
                    if self.handle(event) { break }
                }
            } catch {
                self?.fail(error)
            }
            self?.session = nil
            guard let self else { return }
            if rebuilding {
                if self.phase == .finishing {
                    do {
                        try ScanRebuild.commit(scan)
                    } catch {
                        Self.log.error("Rebuild commit failed: \(String(describing: error), privacy: .public)")
                        self.phase = .failed("Reconstruction failed: the new model could not be saved. \(error.localizedDescription)")
                    }
                }
                if self.phase != .finishing { try? FileManager.default.removeItem(at: ScanRebuild.pendingURL(scan)) }
            }
            guard self.phase == .finishing else { return }
            await ScanPostProcessor.processReconstruction(scan: scan, stats: self.collector.stats)
            if self.phase == .finishing { self.phase = .complete }
        }
    }

    nonisolated static func configuration(checkpoint: URL, keepSurroundings: Bool, highSensitivity: Bool,
                                          photosInOrder: Bool) -> PhotogrammetrySession.Configuration {
        var configuration = PhotogrammetrySession.Configuration()
        configuration.checkpointDirectory = checkpoint
        configuration.isObjectMaskingEnabled = !keepSurroundings
        configuration.featureSensitivity = highSensitivity ? .high : .normal
        configuration.sampleOrdering = photosInOrder ? .sequential : .unordered
        return configuration
    }

    func cancel() {
        session?.cancel()
        runTask?.cancel()
        if phase == .running { phase = .cancelled }
    }

    private var isFailed: Bool {
        if case .failed = phase { return true }
        return false
    }

    private func fail(_ error: Error) {
        guard phase == .running else { return }
        Self.log.error("Session failed: \(String(describing: error), privacy: .public)")
        phase = .failed(ReconstructionFailure.message(stage: nil, detail: error.localizedDescription))
    }

    private static func isModelRequest(_ request: PhotogrammetrySession.Request) -> Bool {
        if case .modelFile = request { return true }
        return false
    }

    /// Returns true when the output stream is finished.
    private func handle(_ event: PhotogrammetrySession.Output) -> Bool {
        switch event {
        case .requestProgress(let request, let fractionComplete):
            if Self.isModelRequest(request) { fraction = fractionComplete }
        case .requestProgressInfo(let request, let info):
            if Self.isModelRequest(request) {
                remaining = info.estimatedRemainingTime
                stageName = info.processingStage.map(Self.name)
                if let stage = info.processingStage { lastStage = stage }
            }
        case .requestError(let request, let error):
            if Self.isModelRequest(request) {
                Self.log.error("Model request failed at stage \(self.lastStage.map(Self.name) ?? "none", privacy: .public): \(String(describing: error), privacy: .public)")
                phase = .failed(ReconstructionFailure.message(stage: lastStage, detail: error.localizedDescription))
                session?.cancel()
                return true
            }
            Self.log.error("Request \(String(describing: request), privacy: .public) failed: \(error.localizedDescription, privacy: .public)")
        case .requestComplete(let request, let result):
            switch result {
            case .modelFile:
                collector.modelWritten = true
                fraction = 1
            case .poses(let poses):
                collector.shotsUsed = poses.posesBySample.count
            case .pointCloud(let cloud):
                collector.sparsePoints = cloud.points.count
            default:
                Self.log.info("Unexpected result for \(String(describing: request), privacy: .public)")
            }
        case .skippedSample(let id):
            collector.skipped.insert(id)
        case .invalidSample(let id, let reason):
            collector.invalid.insert(id)
            Self.log.info("Invalid sample \(id): \(reason, privacy: .public)")
        case .stitchingIncomplete:
            collector.stitchingIncomplete = true
        case .automaticDownsampling:
            collector.automaticDownsampling = true
        case .processingComplete:
            if phase == .running {
                phase = collector.modelWritten ? .finishing : .failed("Reconstruction failed: no model was produced.")
            }
            return true
        case .processingCancelled:
            if phase == .running { phase = .cancelled }
            return true
        default:
            break
        }
        return false
    }

    /// Files in Images/ when reconstruction starts (hidden files excluded).
    private static func imageCount(_ folder: URL) -> Int {
        (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]).count) ?? 0
    }

    nonisolated static func stageLabel(_ stage: PhotogrammetrySession.Output.ProcessingStage) -> String {
        name(stage).lowercased()
    }

    nonisolated static func name(_ stage: PhotogrammetrySession.Output.ProcessingStage) -> String {
        switch stage {
        case .preProcessing: "Preprocessing"
        case .imageAlignment: "Aligning images"
        case .pointCloudGeneration: "Generating point cloud"
        case .meshGeneration: "Generating mesh"
        case .textureMapping: "Mapping texture"
        case .optimization: "Optimizing"
        @unknown default: "Processing"
        }
    }
}

/// Session outputs gathered during one run.
struct ReconstructionStatsCollector {
    let shotsTaken: Int
    let keepSurroundings: Bool
    var shotsUsed: Int?
    var sparsePoints: Int?
    /// Sample ids, so a sample reported twice counts once.
    var skipped: Set<Int> = []
    var invalid: Set<Int> = []
    var stitchingIncomplete = false
    var automaticDownsampling = false
    var modelWritten = false

    var stats: ReconstructionStats {
        ReconstructionStats(shotsTaken: shotsTaken, shotsUsed: shotsUsed,
                            skippedSamples: skipped.count, invalidSamples: invalid.count,
                            stitchingIncomplete: stitchingIncomplete,
                            automaticDownsampling: automaticDownsampling,
                            sparsePoints: sparsePoints, keepSurroundings: keepSurroundings)
    }
}

/// Text shown when a reconstruction fails.
enum ReconstructionFailure {
    /// A failure up to and including image alignment means the photos could not be matched to each other.
    static func message(stage: PhotogrammetrySession.Output.ProcessingStage?, detail: String) -> String {
        switch stage {
        case .preProcessing, .imageAlignment:
            return """
            Reconstruction failed: the photos could not be aligned.

            Reconstruction finds the same surface details in several photos and uses them to work out \
            where the camera was for each one. Too few matching details were found in these photos.

            Transparent, mirror-like and plain single-colour surfaces give few matches. Glass shows what \
            is behind it, so its appearance changes with every camera position. This is a limit of \
            photo-based reconstruction. An opaque, matte object with visible texture works.

            Technical detail: \(detail)
            """
        case let stage?:
            return "Reconstruction failed during \(ReconstructionModel.stageLabel(stage)): \(detail)"
        case nil:
            return "Reconstruction failed: \(detail)"
        }
    }
}

/// Rebuilding a scan that already has a model.
enum ScanRebuild {
    /// Where the new model is written until it is complete.
    static func pendingURL(_ scan: Scan) -> URL { scan.folder.appending(path: "model-rebuild.usdz") }

    static func measurementCount(_ scan: Scan) -> Int {
        (try? MeasurementFile.load(from: scan.measurementsURL).count) ?? 0
    }

    static func pinCount(_ scan: Scan) -> Int { NoteFile.pinCount(at: scan.notesURL) }

    /// Puts the new model in place and removes what belonged to the old one: its measurements, exports and
    /// note pins. Note text is kept.
    static func commit(_ scan: Scan) throws {
        let fm = FileManager.default
        _ = try fm.replaceItemAt(scan.modelURL, withItemAt: pendingURL(scan))
        for stale in [scan.measurementsURL, scan.exportFolder] where fm.fileExists(atPath: stale.path) {
            try fm.removeItem(at: stale)
        }
        try NoteFile.removePins(at: scan.notesURL)
    }
}
