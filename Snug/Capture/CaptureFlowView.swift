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
            .themedScreen()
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
                    .themedScreen()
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
    // Debug panel values (prototype: show everything the session reports).
    var tracking: ObjectCaptureSession.Tracking = .notAvailable
    var isPaused = false
    var canRequestImageCapture = false
    var maxImages = 0
    var imageFiles = 0
    var startedAt = Date()
    var capturingSince: Date?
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
        startedAt = .now
        maxImages = session.maximumNumberOfInputImages
        let imagesFolder = scan.imagesFolder

        // ObjectCaptureSession is not Observable, and on device its stateUpdates
        // stream did not deliver .ready (session.state read ready while the
        // stream stayed silent). Read the session's own properties instead.
        tasks.append(Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                if self.state != session.state {
                    self.state = session.state
                    if session.state == .capturing, self.capturingSince == nil { self.capturingSince = .now }
                    print("[capture] state=\(session.state)")
                }
                if self.tracking != session.cameraTracking { self.tracking = session.cameraTracking }
                if self.isPaused != session.isPaused { self.isPaused = session.isPaused }
                if self.canRequestImageCapture != session.canRequestImageCapture {
                    self.canRequestImageCapture = session.canRequestImageCapture
                }
                if self.maxImages != session.maximumNumberOfInputImages {
                    self.maxImages = session.maximumNumberOfInputImages
                }
                let files = (try? FileManager.default.contentsOfDirectory(atPath: imagesFolder.path).count) ?? 0
                if self.imageFiles != files { self.imageFiles = files }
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
    /// While capturing, Finish and New Pass stay hidden so they do not cover the
    /// capture view. A tap on the screen shows them; a tap outside them hides them.
    @State private var showCaptureControls = false

    var body: some View {
        ZStack {
            if let session = model.session {
                ObjectCaptureView(session: session)
                    .ignoresSafeArea()
            } else {
                Color.black.ignoresSafeArea()
            }
            if model.state == .capturing {
                // Only present while capturing, so the bounding-box drag in the
                // detecting state still reaches ObjectCaptureView.
                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .onTapGesture { showCaptureControls.toggle() }
                    .accessibilityLabel(showCaptureControls ? "Hide controls" : "Show controls")
                    .accessibilityAddTraits(.isButton)
            }
            overlay
        }
        .animation(.easeInOut(duration: 0.2), value: showCaptureControls)
        // The camera feed is always dark: Theme colours resolve to their dark values
        // for this subtree only; nothing outside it is affected.
        .environment(\.colorScheme, .dark)
        .keepScreenAwake()
        .task { model.start(scan: scan) }
        .onChange(of: model.state) { _, state in
            if state != .capturing { showCaptureControls = false }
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
                    ThemeChip(text: "\(model.shots) shots").monospacedDigit()
                }
            }
            .padding()
            .foregroundStyle(Theme.Colors.textPrimary)
            CaptureInfoCard(model: model, mode: scan.mode)
                .padding(.horizontal)
            Spacer()
            controls
                .padding(.bottom, 32)
        }
    }

    @ViewBuilder
    private var controls: some View {
        switch model.state {
        case .initializing:
            ProgressView().tint(Theme.Colors.textPrimary)
        case .ready:
            Button(scan.mode == .object ? "Continue" : "Start Capture") {
                guard let session = model.session else { return }
                switch scan.mode {
                case .object: _ = session.startDetecting()
                case .area: session.startCapturing()
                }
            }
            .buttonStyle(.themePrimary)
        case .detecting:
            Button("Start Capture") { model.session?.startCapturing() }
                .buttonStyle(.themePrimary)
        case .capturing:
            if showCaptureControls {
                HStack(spacing: 16) {
                    if model.userCompletedPass {
                        Button("New Pass") {
                            model.session?.beginNewScanPass()
                            showCaptureControls = false
                        }
                        .buttonStyle(.themeSecondary)
                    }
                    Button("Finish") { model.session?.finish() }
                        .buttonStyle(.themePrimary)
                }
                .transition(.opacity)
            }
        case .finishing, .completed:
            VStack {
                ProgressView().tint(Theme.Colors.textPrimary)
                Text("Finishing capture")
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.textPrimary)
            }
        case .failed(let error):
            VStack(spacing: 12) {
                Text("Capture failed: \(error.localizedDescription)")
                    .font(Theme.Fonts.body)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Theme.Colors.textPrimary)
                Button("Close") {
                    model.stop()
                    onCancel()
                }
                .buttonStyle(.themePrimary)
            }
            .padding()
            .captureSurface()
            .padding(.horizontal)
        @unknown default:
            EmptyView()
        }
    }
}
private extension View {
    /// Theme surface at 85% over the camera feed, card corners, 1 px separator edge.
    func captureSurface() -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        return background(Theme.Colors.surface.opacity(0.85), in: shape)
            .overlay(shape.strokeBorder(Theme.Colors.separator, lineWidth: 1))
    }
}

/// One card at the top of the capture screen. Tap flips it between the
/// instructions (front, shown first) and a short stats view (back).
/// Warnings show on both sides.
private struct CaptureInfoCard: View {
    let model: CaptureModel
    let mode: ScanMode
    @State private var showStats = false

    var body: some View {
        ZStack(alignment: .top) {
            CaptureGuidance(model: model, mode: mode)
                .opacity(showStats ? 0 : 1)
            CaptureDebugPanel(model: model, mode: mode)
                .opacity(showStats ? 1 : 0)
                .rotation3DEffect(.degrees(180), axis: (x: 0, y: 1, z: 0))
        }
        .rotation3DEffect(.degrees(showStats ? 180 : 0), axis: (x: 0, y: 1, z: 0))
        .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
        .onTapGesture { showStats.toggle() }
        .animation(.easeInOut(duration: 0.35), value: showStats)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(showStats ? "Shows instructions" : "Shows capture stats")
    }
}

/// Back of the info card: warnings, then four live stats.
private struct CaptureDebugPanel: View {
    let model: CaptureModel
    let mode: ScanMode

    var body: some View {
        let problems = CaptureGuidance.lines(model: model, mode: mode).filter(\.isProblem)
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 4) {
                ForEach(problems, id: \.text) { line in
                    Text(line.text)
                        .font(Theme.Fonts.body.weight(.semibold))
                        .foregroundStyle(Theme.Colors.check)
                }
                VStack(alignment: .leading, spacing: 2) {
                    row("state", Self.text(model.state))
                    row("tracking", Self.text(model.tracking))
                    row("shots", "\(model.shots) / \(model.maxImages)")
                    row("capturing for", model.capturingSince.map { Self.seconds(context.date.timeIntervalSince($0)) } ?? "-")
                }
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .captureSurface()
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text(k)
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(width: 130, alignment: .leading)
            Text(v)
                .font(Theme.Fonts.numeralSmall)
                .foregroundStyle(Theme.Colors.textPrimary)
        }
    }

    static func seconds(_ t: TimeInterval) -> String { String(format: "%.0f s", max(t, 0)) }

    static func text(_ s: ObjectCaptureSession.CaptureState) -> String {
        switch s {
        case .initializing: "initializing"
        case .ready: "ready"
        case .detecting: "detecting"
        case .capturing: "capturing"
        case .finishing: "finishing"
        case .completed: "completed"
        case .failed(let e): "failed: \(e.localizedDescription)"
        @unknown default: "unknown"
        }
    }

    static func text(_ t: ObjectCaptureSession.Tracking) -> String {
        switch t {
        case .notAvailable: "not available"
        case .normal: "normal"
        case .limited(let r):
            switch r {
            case .initializing: "limited: initializing"
            case .relocalizing: "limited: relocalizing"
            case .excessiveMotion: "limited: excessive motion"
            case .insufficientFeatures: "limited: insufficient features"
            @unknown default: "limited: other"
            }
        @unknown default: "unknown"
        }
    }

    static func text(_ f: ObjectCaptureSession.Feedback) -> String {
        switch f {
        case .objectTooClose: "too close"
        case .objectTooFar: "too far"
        case .movingTooFast: "moving too fast"
        case .environmentLowLight: "low light"
        case .environmentTooDark: "too dark"
        case .outOfFieldOfView: "out of view"
        case .objectNotFlippable: "not flippable"
        case .overCapturing: "over-capturing"
        case .objectNotDetected: "object not detected"
        @unknown default: "other"
        }
    }
}
/// Front of the info card: what to do with the iPhone now.
/// Problems (feedback, tracking) take priority over the normal next step.
private struct CaptureGuidance: View {
    let model: CaptureModel
    let mode: ScanMode

    var body: some View {
        let lines = Self.lines(model: model, mode: mode)
        VStack(spacing: 6) {
            ForEach(lines, id: \.text) { line in
                Text(line.text)
                    .font(line.isProblem ? Font.title3.weight(.semibold) : Theme.Fonts.body.weight(.medium))
                    .foregroundStyle(line.isProblem ? Theme.Colors.check : Theme.Colors.textPrimary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity)
        .captureSurface()
        .animation(.easeInOut(duration: 0.2), value: lines.map(\.text))
    }

    struct Line { let text: String; let isProblem: Bool }

    static func lines(model: CaptureModel, mode: ScanMode) -> [Line] {
        var out: [Line] = []
        if case .limited(let reason) = model.tracking {
            let t: String = switch reason {
            case .initializing: "Starting tracking. Move the iPhone slowly side to side."
            case .relocalizing: "Tracking lost. Point back at an area you already scanned."
            case .excessiveMotion: "Hold the iPhone steadier."
            case .insufficientFeatures: "Not enough detail. Aim at a surface with texture or edges."
            @unknown default: "Tracking limited. Move slowly."
            }
            out.append(Line(text: t, isProblem: true))
        }
        let order: [ObjectCaptureSession.Feedback] = [
            .environmentTooDark, .environmentLowLight, .movingTooFast, .outOfFieldOfView,
            .objectNotDetected, .objectTooClose, .objectTooFar, .overCapturing, .objectNotFlippable,
        ]
        for f in order where model.feedback.contains(f) {
            out.append(Line(text: text(f, mode: mode), isProblem: true))
        }
        out.append(Line(text: step(model: model, mode: mode), isProblem: false))
        return out
    }

    static func text(_ f: ObjectCaptureSession.Feedback, mode: ScanMode) -> String {
        let subject = mode == .object ? "the object" : "the surface"
        return switch f {
        case .environmentTooDark: "Too dark to capture. Turn on more light."
        case .environmentLowLight: "Low light. Add light for sharper shots."
        case .movingTooFast: "Moving too fast. Slow down."
        case .outOfFieldOfView: "Point the camera back at \(subject)."
        case .objectNotDetected: "No object found. Centre it in the frame."
        case .objectTooClose: "Too close. Move the iPhone back."
        case .objectTooFar: "Too far. Move the iPhone closer."
        case .overCapturing: "Enough shots from here. Move to a new angle."
        case .objectNotFlippable: "This object cannot be flipped. Keep it in place."
        @unknown default: "Adjust position."
        }
    }

    static func step(model: CaptureModel, mode: ScanMode) -> String {
        switch model.state {
        case .initializing:
            return "Starting camera."
        case .ready:
            return mode == .object
                ? "Aim the dot at the object, then tap Continue."
                : "Aim at the surface, then tap Start Capture."
        case .detecting:
            return "Drag the box edges to fit the object, then tap Start Capture."
        case .capturing:
            if model.userCompletedPass {
                return "Pass complete. Tap the screen for Finish, or New Pass for another height."
            }
            return mode == .object
                ? "Walk slowly around the object. Shots are taken automatically (\(model.shots) so far). Tap the screen for Finish."
                : "Sweep slowly across the surface and around the part. Shots are taken automatically (\(model.shots) so far). Tap the screen for Finish."
        case .finishing, .completed:
            return "Saving shots."
        case .failed:
            return "Capture failed. Tap Close."
        @unknown default:
            return ""
        }
    }
}
#endif
