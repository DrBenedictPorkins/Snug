import SwiftUI

/// Slide-up sheet: why a scan's photos may be reconstructed on a Mac instead of the phone.
struct MacReconstructionInfo: View {
    @Environment(\.dismiss) private var dismiss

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
                1. Tap Export for Mac reconstruction and AirDrop the zip to the Mac.
                2. Run snug-recon on the zip. It needs macOS 15 or later on Apple silicon or a Mac with a supported GPU.
                3. Use --no-background for an object scan, --keep-surroundings for an area scan.
                """),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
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
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
