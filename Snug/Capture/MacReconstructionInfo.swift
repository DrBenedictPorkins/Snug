import SwiftUI

/// Slide-up sheet: why and how to reconstruct a scan's photos on a Mac, with the
/// photo export (AirDrop via the share sheet) and the link to snug-recon.
struct MacReconstructionInfo: View {
    @Environment(\.dismiss) private var dismiss
    /// The scan whose photos are exported. nil: the sheet explains only.
    var scan: Scan? = nil

    @State private var zipping = false
    @State private var zipError: String?
    @State private var shareItems: ShareItems?

    static let summary = """
        iPhone builds models only at Apple's lowest detail level. On a Mac, snug-recon \
        builds the same photos at full detail, with finer surface shape and sharper edges, \
        and writes an STL in millimetres. It is free and open source.
        """

    /// snug-recon's folder in the public repo; GitHub shows its README there.
    static let toolURL = URL(string: "https://github.com/DrBenedictPorkins/Snug/tree/main/MacTool")!

    struct Section: Identifiable {
        let title: String
        let body: String
        var id: String { title }
    }

    static let sections: [Section] = [
        Section(title: "Detail",
                body: """
                On iPhone, Apple's reconstruction runs only at its lowest detail level ("reduced"). \
                The model is limited to 250,000 polygons. On a Mac, the same photos can be built at \
                medium, full or raw detail, which keeps finer surface shape and sharper edges.
                """),
        Section(title: "Difficult scans",
                body: """
                In testing, a Mac built models from two scans that failed on the phone. The results \
                were weak, with many photos left unplaced: \
                glass, mirror-like and plain surfaces remain hard on any machine.
                """),
        Section(title: "What you lose",
                body: """
                The Mac model is not brought back into Snug, so it cannot be measured here. Measure \
                it in a CAD or mesh tool instead. The Mac tool writes an STL already in millimetres.
                """),
        Section(title: "How",
                body: """
                1. Tap Export photos above and AirDrop the zip to the Mac.
                2. Run snug-recon on the zip. It needs macOS 15 or later on Apple silicon or a Mac with a supported GPU.
                3. Use --no-background for an object scan, --keep-surroundings for an area scan.
                """),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(Self.summary)
                        .font(Theme.Fonts.body)
                        .fixedSize(horizontal: false, vertical: true)
                    actions
                    ForEach(Self.sections) { section in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(section.title).font(Theme.Fonts.sectionTitle)
                            Text(section.body)
                                .font(Theme.Fonts.body)
                                .foregroundStyle(Theme.Colors.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle("Reconstruct on a Mac")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .foregroundStyle(Theme.Colors.textPrimary)
            .background(Theme.Colors.background.ignoresSafeArea())
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .sheet(item: $shareItems) { ShareSheet(urls: $0.urls) }
    }

    /// Export photos (when there is a scan with photos) and the GitHub link.
    private var actions: some View {
        VStack(spacing: 10) {
            if let scan, scan.imageCount > 0 {
                if zipping {
                    HStack(spacing: 8) {
                        ProgressView().tint(Theme.Colors.textSecondary)
                        Text(ExportLogic.imagesSubtitle(count: scan.imageCount, zip: nil, isPreparing: true))
                            .font(Theme.Fonts.body)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                } else {
                    Button("Export photos", systemImage: "square.and.arrow.up") { Task { await export(scan) } }
                        .buttonStyle(.themePrimary)
                }
                if let zipError {
                    Text(zipError)
                        .font(Theme.Fonts.caption)
                        .foregroundStyle(Theme.Colors.poor)
                        .multilineTextAlignment(.center)
                }
            }
            Link(destination: Self.toolURL) {
                Label("Get snug-recon on GitHub", systemImage: "arrow.up.right.square")
            }
            .buttonStyle(.themeSecondary)
            Text("The GitHub page has build steps and usage.")
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    /// Zips the photos (or reuses a current zip) and opens the share sheet.
    private func export(_ scan: Scan) async {
        zipping = true
        zipError = nil
        defer { zipping = false }
        do {
            let url = try await Task.detached { try ExportDisk.imagesZip(scan: scan) }.value
            shareItems = ShareItems(urls: [url])
        } catch {
            zipError = "The photos could not be zipped. \(error.localizedDescription)"
        }
    }
}
