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
            .themedScreen()
    }
#else
    @State private var model = ReconstructionModel()
    /// Defaults on for Area scans, off for Object scans.
    @State private var keepSurroundings: Bool
    @State private var highSensitivity = false
    @State private var photosInOrder = false
    @State private var showMacInfo = false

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
        .themedScreen()
    }

    private func start() {
        model.start(scan: scan, keepSurroundings: keepSurroundings,
                    highSensitivity: highSensitivity, photosInOrder: photosInOrder)
    }

    /// Informational note shown while the phone reconstructs.
    private var macNote: some View {
        VStack(spacing: 6) {
            Label("A Mac builds more detailed models than iPhone.", systemImage: "info.circle")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
            Text("snug-recon is a free command-line tool that reconstructs a Snug photo export on a Mac at full detail.")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
            Link("snug-recon on GitHub", destination: MacReconstructionInfo.toolURL)
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.accentText)
        }
        .multilineTextAlignment(.center)
        .padding(.top, 12)
    }

    /// Options and the start buttons. Scrolls on small screens.
    private var idleContent: some View {
        VStack(spacing: 20) {
            Text("Reconstruct").font(Theme.Fonts.title)
            Toggle("Keep surroundings", isOn: $keepSurroundings)
                .tint(Theme.Colors.accent)
                .padding(.horizontal)
            Text(keepSurroundings
                 ? "On: the model includes the surface and surroundings."
                 : "Off: the model contains the object only.")
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.Colors.textSecondary)
                .multilineTextAlignment(.center)
            Toggle("High sensitivity", isOn: $highSensitivity)
                .tint(Theme.Colors.accent)
                .padding(.horizontal)
            Text("Searches harder for matching detail. For objects with little surface texture.")
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.Colors.textSecondary)
                .multilineTextAlignment(.center)
            Toggle("Photos in order", isOn: $photosInOrder)
                .tint(Theme.Colors.accent)
                .padding(.horizontal)
            Text("Treats each photo as taken next to the one before it.")
                .font(Theme.Fonts.body)
                .foregroundStyle(Theme.Colors.textSecondary)
                .multilineTextAlignment(.center)
            HStack {
                Button("Close", action: onDone)
                    .buttonStyle(.themeSecondary)
                Button("Reconstruct") { start() }
                    .buttonStyle(.themePrimary)
            }
            Button("Reconstruct on a Mac", systemImage: "desktopcomputer") { showMacInfo = true }
                .buttonStyle(.themeSecondary)
        }
    }

    @ViewBuilder
    private var content: some View {
        VStack(spacing: 20) {
            switch model.phase {
            case .idle:
                ScrollView {
                    idleContent
                        .padding(.vertical)
                }
                .scrollBounceBehavior(.basedOnSize)
            case .running:
                ProgressView(value: model.fraction)
                    .tint(Theme.Colors.accent)
                    .padding(.horizontal)
                Text("Reconstructing \(Int(model.fraction * 100))%")
                    .font(Theme.Fonts.numeral)
                if let stage = model.stageName {
                    Text(stage)
                        .font(Theme.Fonts.body)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                if let remaining = model.remaining {
                    Text("About \(RemainingTimeFormat.string(remaining)) remaining")
                        .font(Theme.Fonts.numeralSmall)
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
                Button("Cancel") { model.cancel() }
                    .buttonStyle(.themeSecondary)
                macNote
            case .finishing:
                ProgressView().tint(Theme.Colors.accent)
                Text("Measuring the model")
                    .font(Theme.Fonts.sectionTitle)
            case .complete:
                ProgressView().tint(Theme.Colors.accent)
            case .failed(let message):
                Text(message)
                    .font(Theme.Fonts.body)
                    .foregroundStyle(Theme.Colors.poor)
                    .multilineTextAlignment(.center)
                HStack {
                    Button("Retry") { start() }
                        .buttonStyle(.themeSecondary)
                    Button("Close", action: onDone)
                        .buttonStyle(.themePrimary)
                }
            case .cancelled:
                Text("Reconstruction cancelled.")
                    .font(Theme.Fonts.body)
                HStack {
                    Button("Restart") { start() }
                        .buttonStyle(.themeSecondary)
                    Button("Close", action: onDone)
                        .buttonStyle(.themePrimary)
                }
            }
        }
        .padding()
        .keepScreenAwake()
        .sheet(isPresented: $showMacInfo) { MacReconstructionInfo(scan: scan) }
        .onChange(of: model.phase) { _, phase in
            if phase == .complete { onDone() }
        }
    }
#endif
}

extension View {
    /// Theme background and text colours for the full-screen reconstruction and unsupported views.
    func themedScreen() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(Theme.Colors.textPrimary)
            .tint(Theme.Colors.accent)
            .background(Theme.Colors.background.ignoresSafeArea())
    }
}
