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

    private var session: PhotogrammetrySession?
    private var runTask: Task<Void, Never>?
    private var collector = ReconstructionStatsCollector(shotsTaken: 0, keepSurroundings: false)

    private static let log = Logger(subsystem: "com.byteclub.snug", category: "Reconstruction")

    /// - Parameter keepSurroundings: false masks out everything but the object
    ///   (PhotogrammetrySession default); true keeps the surface and surroundings.
    func start(scan: Scan, keepSurroundings: Bool) {
        guard phase == .idle || phase == .cancelled || isFailed else { return }
        phase = .running
        fraction = 0
        remaining = nil
        stageName = nil

        let images = scan.imagesFolder
        let checkpoint = scan.checkpointFolder
        let output = scan.modelURL
        collector = ReconstructionStatsCollector(shotsTaken: Self.imageCount(images), keepSurroundings: keepSurroundings)

        runTask = Task { [weak self] in
            do {
                var configuration = PhotogrammetrySession.Configuration()
                configuration.checkpointDirectory = checkpoint
                configuration.isObjectMaskingEnabled = !keepSurroundings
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
            guard let self, self.phase == .finishing else { return }
            await ScanPostProcessor.processReconstruction(scan: scan, stats: self.collector.stats)
            if self.phase == .finishing { self.phase = .complete }
        }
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
        phase = .failed(error.localizedDescription)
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
            }
        case .requestError(let request, let error):
            if Self.isModelRequest(request) {
                phase = .failed(error.localizedDescription)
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
                phase = collector.modelWritten ? .finishing : .failed("No model was produced.")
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

    private static func name(_ stage: PhotogrammetrySession.Output.ProcessingStage) -> String {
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
