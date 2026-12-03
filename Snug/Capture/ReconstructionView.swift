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
    @State private var zipping = false
    @State private var zipError: String?
    @State private var shareItems: ShareItems?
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

    /// Zips the photos (or reuses a current zip) and opens the share sheet.
    private func exportForMac() async {
        zipping = true
        zipError = nil
        defer { zipping = false }
        let scan = scan
        do {
            let url = try await Task.detached { try ExportDisk.imagesZip(scan: scan) }.value
            shareItems = ShareItems(urls: [url])
        } catch {
            zipError = "The photos could not be zipped. \(error.localizedDescription)"
        }
    }

    @ViewBuilder
    private var content: some View {
        VStack(spacing: 20) {
            switch model.phase {
            case .idle:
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
                .disabled(zipping)
                if zipping {
                    HStack(spacing: 8) {
                        ProgressView().tint(Theme.Colors.textSecondary)
                        Text(ExportLogic.imagesSubtitle(count: scan.imageCount, zip: nil, isPreparing: true))
                            .font(Theme.Fonts.body)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                } else {
                    Button("Export for Mac reconstruction") { Task { await exportForMac() } }
                        .buttonStyle(.themeSecondary)
                        .disabled(scan.imageCount == 0)
                }
                Button("Why reconstruct on a Mac?") { showMacInfo = true }
                    .font(Theme.Fonts.caption)
                    .foregroundStyle(Theme.Colors.accentText)
                if let zipError {
                    Text(zipError)
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.poor)
                        .multilineTextAlignment(.center)
                }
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
        .sheet(item: $shareItems) { ShareSheet(urls: $0.urls) }
        .sheet(isPresented: $showMacInfo) { MacReconstructionInfo() }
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
