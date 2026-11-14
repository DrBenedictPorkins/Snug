import SwiftUI

/// Full-screen capture then on-device reconstruction for one new scan.
/// The caller has already created `scan` via ScanStore.createScan(mode:).
/// Calls `onDone` when the person leaves (finished, cancelled, or failed).
/// Owner: capture agent.
struct CaptureFlowView: View {
    let scan: Scan
    var onDone: () -> Void

#if targetEnvironment(simulator)
    var body: some View {
        UnsupportedView(message: "Capture requires a device with LiDAR.", onDone: onDone)
    }
#else
    private enum Stage { case capturing, reconstructing }
    @State private var stage: Stage = .capturing

    var body: some View {
        switch stage {
        case .capturing:
            if ObjectCaptureSession.isSupported {
                CaptureSessionView(scan: scan, onCancel: onDone) { stage = .reconstructing }
            } else {
                UnsupportedView(message: "This device does not support object capture. LiDAR is required.",
                                onDone: onDone)
            }
        case .reconstructing:
            ReconstructionView(scan: scan, onDone: onDone)
        }
    }
#endif
}

#if !targetEnvironment(simulator)
import RealityKit


/// Mirrors ObjectCaptureSession state into observable properties.
@MainActor
@Observable
private final class CaptureModel {
    var state: ObjectCaptureSession.CaptureState = .initializing
    var shots = 0
    var userCompletedPass = false
    var feedback: Set<ObjectCaptureSession.Feedback> = []
    private(set) var session: ObjectCaptureSession?
    private var tasks: [Task<Void, Never>] = []

    func start(scan: Scan) {
        guard session == nil else { return }
        let session = ObjectCaptureSession()
        self.session = session
        var configuration = ObjectCaptureSession.Configuration()
        configuration.checkpointDirectory = scan.checkpointFolder
        session.start(imagesDirectory: scan.imagesFolder, configuration: configuration)
        state = session.state

        // ObjectCaptureSession is not Observable, and on device its stateUpdates
        // stream did not deliver .ready (session.state read ready while the
        // stream stayed silent). Read the session's own properties instead.
        tasks.append(Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if self.state != session.state { self.state = session.state; print("[capture] state=\(session.state)") }
                if self.shots != session.numberOfShotsTaken { self.shots = session.numberOfShotsTaken }
                if self.userCompletedPass != session.userCompletedScanPass {
                    self.userCompletedPass = session.userCompletedScanPass
                }
                if self.feedback != session.feedback { self.feedback = session.feedback }
                try? await Task.sleep(for: .milliseconds(250))
            }
        })
    }

    func stop() {
        tasks.forEach { $0.cancel() }
        tasks = []
        session = nil
    }
}

private struct CaptureSessionView: View {
    let scan: Scan
    var onCancel: () -> Void
    var onCompleted: () -> Void

    @State private var model = CaptureModel()

    var body: some View {
        ZStack {
            if let session = model.session {
                ObjectCaptureView(session: session)
                    .ignoresSafeArea()
            } else {
                Color.black.ignoresSafeArea()
            }
            overlay
        }
        .keepScreenAwake()
        .task { model.start(scan: scan) }
        .onChange(of: model.state) { _, state in
            if state == .completed {
                model.stop()
                onCompleted()
            }
        }
    }

    private var overlay: some View {
        VStack {
            HStack {
                Button("Cancel") {
                    model.session?.cancel()
                    model.stop()
                    onCancel()
                }
                Spacer()
                if model.state == .capturing {
                    Text("\(model.shots) shots").monospacedDigit()
                }
            }
            .padding()
            .foregroundStyle(.white)
            Spacer()
            controls
                .padding(.bottom, 32)
        }
    }

    @ViewBuilder
    private var controls: some View {
        switch model.state {
        case .initializing:
            ProgressView().tint(.white)
        case .ready:
            Button(scan.mode == .object ? "Continue" : "Start Capture") {
                guard let session = model.session else { return }
                switch scan.mode {
                case .object: _ = session.startDetecting()
                case .area: session.startCapturing()
                }
            }
            .buttonStyle(.borderedProminent)
        case .detecting:
            Button("Start Capture") { model.session?.startCapturing() }
                .buttonStyle(.borderedProminent)
        case .capturing:
            HStack(spacing: 16) {
                if model.userCompletedPass {
                    Button("New Pass") { model.session?.beginNewScanPass() }
                        .buttonStyle(.bordered)
                }
                Button("Finish") { model.session?.finish() }
                    .buttonStyle(.borderedProminent)
            }
        case .finishing, .completed:
            VStack {
                ProgressView().tint(.white)
                Text("Finishing capture").foregroundStyle(.white)
            }
        case .failed(let error):
            VStack(spacing: 12) {
                Text("Capture failed: \(error.localizedDescription)")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)
                Button("Close") {
                    model.stop()
                    onCancel()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding()
        @unknown default:
            EmptyView()
        }
    }
}
#endif
