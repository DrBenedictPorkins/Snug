import Foundation
import Observation
import RealityKit

/// Drives one PhotogrammetrySession for a scan.
@MainActor
@Observable
final class ReconstructionModel {
    enum Phase: Equatable {
        case idle
        case running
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

        runTask = Task { [weak self] in
            do {
                var configuration = PhotogrammetrySession.Configuration()
                configuration.checkpointDirectory = checkpoint
                configuration.isObjectMaskingEnabled = !keepSurroundings
                let session = try PhotogrammetrySession(input: images, configuration: configuration)
                self?.session = session
                try session.process(requests: [.modelFile(url: output, detail: .reduced)])
                for try await event in session.outputs {
                    guard let self else { return }
                    if self.handle(event) { break }
                }
            } catch {
                self?.fail(error)
            }
            self?.session = nil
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

    /// Returns true when the output stream is finished.
    private func handle(_ event: PhotogrammetrySession.Output) -> Bool {
        switch event {
        case .requestProgress(_, let fractionComplete):
            fraction = fractionComplete
        case .requestProgressInfo(_, let info):
            remaining = info.estimatedRemainingTime
            stageName = info.processingStage.map(Self.name)
        case .requestError(_, let error):
            phase = .failed(error.localizedDescription)
            return true
        case .requestComplete:
            fraction = 1
        case .processingComplete:
            if phase == .running { phase = .complete }
            return true
        case .processingCancelled:
            if phase == .running { phase = .cancelled }
            return true
        default:
            break
        }
        return false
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
