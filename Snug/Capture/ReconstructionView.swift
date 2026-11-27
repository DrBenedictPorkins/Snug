import SwiftUI
import RealityKit

/// Runs PhotogrammetrySession on scan.imagesFolder -> scan.modelURL (.reduced),
/// with progress. Usable standalone from the scan list for a scan with images
/// but no model. Owner: capture agent.
struct ReconstructionView: View {
    let scan: Scan
    var onDone: () -> Void

#if targetEnvironment(simulator)
    var body: some View {
        UnsupportedView(message: "Reconstruction requires a physical device.", onDone: onDone)
    }
#else
    @State private var model = ReconstructionModel()
    /// Defaults on for Area scans, off for Object scans.
    @State private var keepSurroundings: Bool

    init(scan: Scan, onDone: @escaping () -> Void) {
        self.scan = scan
        self.onDone = onDone
        _keepSurroundings = State(initialValue: scan.mode == .area)
    }

    var body: some View {
        Group {
            if !PhotogrammetrySession.isSupported {
                UnsupportedView(message: "This device does not support on-device reconstruction.", onDone: onDone)
            } else {
                content
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        VStack(spacing: 20) {
            switch model.phase {
            case .idle:
                Text("Reconstruct").font(.title2.weight(.semibold))
                Toggle("Keep surroundings", isOn: $keepSurroundings)
                    .padding(.horizontal)
                Text(keepSurroundings
                     ? "On: the model includes the surface and surroundings."
                     : "Off: the model contains the object only.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                HStack {
                    Button("Close", action: onDone)
                    Button("Reconstruct") { model.start(scan: scan, keepSurroundings: keepSurroundings) }
                        .buttonStyle(.borderedProminent)
                }
            case .running:
                ProgressView(value: model.fraction)
                    .padding(.horizontal)
                Text("Reconstructing \(Int(model.fraction * 100))%")
                    .font(.headline)
                    .monospacedDigit()
                if let stage = model.stageName {
                    Text(stage).foregroundStyle(.secondary)
                }
                if let remaining = model.remaining {
                    Text("About \(RemainingTimeFormat.string(remaining)) remaining")
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Button("Cancel") { model.cancel() }
            case .complete:
                ProgressView()
            case .failed(let message):
                Text("Reconstruction failed: \(message)")
                    .multilineTextAlignment(.center)
                HStack {
                    Button("Retry") { model.start(scan: scan, keepSurroundings: keepSurroundings) }
                    Button("Close", action: onDone)
                        .buttonStyle(.borderedProminent)
                }
            case .cancelled:
                Text("Reconstruction cancelled.")
                HStack {
                    Button("Restart") { model.start(scan: scan, keepSurroundings: keepSurroundings) }
                    Button("Close", action: onDone)
                        .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding()
        .keepScreenAwake()
        .onChange(of: model.phase) { _, phase in
            if phase == .complete { onDone() }
        }
    }
#endif
}
