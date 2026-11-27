import SwiftUI
import Observation

/// State for one scan's measure screen.
@MainActor
@Observable
final class MeasureSession {
    var measurements: [SnugMeasurement] = []
    var pending: SIMD3<Float>?
    var selectedID: UUID?
    var statusError: String?
    var loadError: String?
    var isLoading = false
    /// Model bounds in millimetres (x, y, z), set once the model has loaded.
    var extentsMM: SIMD3<Double>?
    /// Screen positions (view space) of the width, depth and height labels; nil when not projectable.
    var labelPoints: [CGPoint?] = [nil, nil, nil]
    var showBox = true {
        didSet { viewer.setBoxVisible(showBox); updateLabels() }
    }

    @ObservationIgnored let viewer = ViewerController()
    @ObservationIgnored private var scan: Scan?
    @ObservationIgnored private var modelLoaded = false

    /// Safe to call again: measurements load once; the model loads when it first exists
    /// (a scan can be reconstructed while the screen is open).
    func start(scan: Scan) async {
        if self.scan == nil {
            self.scan = scan
            do {
                measurements = try MeasurementFile.load(from: scan.measurementsURL)
            } catch {
                statusError = "measurements.json could not be read: \(error.localizedDescription)"
            }
        }
        guard scan.hasModel, !modelLoaded, !isLoading else { return }
        viewer.onPick = { [weak self] p in self?.pick(p) }
        viewer.onViewChange = { [weak self] in self?.updateLabels() }
        isLoading = true
        do {
            try await viewer.load(url: scan.modelURL)
            modelLoaded = true
            if let b = viewer.worldBounds {
                extentsMM = BoxGeometry.extentsMM(min: b.min, max: b.max)
            }
            viewer.setBoxVisible(showBox)
        } catch {
            loadError = "model.usdz could not be loaded: \(error.localizedDescription)"
        }
        isLoading = false
        refresh()
        updateLabels()
    }

    /// Re-projects the three box-edge midpoints. Only writes when a value changed.
    func updateLabels() {
        var next: [CGPoint?] = [nil, nil, nil]
        if showBox, let b = viewer.worldBounds {
            let a = BoxGeometry.labelAnchors(min: b.min, max: b.max)
            next = viewer.project([a.width, a.depth, a.height])
        }
        if next != labelPoints { labelPoints = next }
    }

    func pick(_ point: SIMD3<Float>) {
        guard let a = pending else {
            pending = point
            refresh()
            return
        }
        let m = SnugMeasurement(label: MeasureLabels.nextLabel(existing: measurements.map(\.label)),
                                pointA: a, pointB: point)
        measurements.append(m)
        pending = nil
        selectedID = m.id
        save()
        refresh()
    }

    func select(_ id: UUID) {
        selectedID = (selectedID == id) ? nil : id
        refresh()
    }

    func rename(_ id: UUID, to label: String) {
        guard let i = measurements.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        measurements[i].label = trimmed
        save()
    }

    func delete(_ id: UUID) {
        measurements.removeAll { $0.id == id }
        if selectedID == id { selectedID = nil }
        save()
        refresh()
    }

    func clearPending() {
        pending = nil
        refresh()
    }

    private func save() {
        guard let scan else { return }
        do {
            try MeasurementFile.save(measurements, to: scan.measurementsURL)
            statusError = nil
        } catch {
            statusError = "measurements.json could not be written: \(error.localizedDescription)"
        }
    }

    private func refresh() {
        viewer.showMarkers(measurements: measurements, pending: pending, selected: selectedID)
    }
}

struct ViewerRepresentable: UIViewRepresentable {
    let controller: ViewerController
    func makeUIView(context: Context) -> ViewerARView { controller.arView }
    func updateUIView(_ uiView: ViewerARView, context: Context) {}
}

/// Orbit/zoom viewer with two-point measurement. Owner: measure agent.
struct ModelViewerView: View {
    let scan: Scan

    @State private var session = MeasureSession()
    @State private var renameID: UUID?
    @State private var renameText = ""

    var body: some View {
        VStack(spacing: 0) {
            if !scan.hasModel {
                Text("model.usdz not found in this scan folder.")
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ZStack {
                    ViewerRepresentable(controller: session.viewer)
                    if session.isLoading { ProgressView().tint(Theme.Colors.textSecondary) }
                    if let e = session.loadError {
                        Text(e).foregroundStyle(Theme.Colors.textPrimary).padding().multilineTextAlignment(.center)
                    }
                }
                .frame(maxHeight: .infinity)
                statusBar
                measurementList.frame(height: 200)
            }
        }
        .navigationTitle("Measure")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            session.showBox = false   // this older screen has no box
            await session.start(scan: scan)
        }
        .alert("Rename", isPresented: Binding(
            get: { renameID != nil }, set: { if !$0 { renameID = nil } })) {
            TextField("Label", text: $renameText)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                if let id = renameID { session.rename(id, to: renameText) }
            }
        }
    }

    private var statusBar: some View {
        HStack {
            Text(statusText).font(Theme.Fonts.numeralSmall).foregroundStyle(Theme.Colors.textSecondary)
            Spacer()
            if session.pending != nil {
                Button("Clear point") { session.clearPending() }
                    .font(Theme.Fonts.body).foregroundStyle(Theme.Colors.accentText)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(Theme.Colors.surface)
    }

    private var statusText: String {
        if let e = session.statusError { return e }
        if session.pending != nil { return "Tap the second point." }
        if let id = session.selectedID, let m = session.measurements.first(where: { $0.id == id }) {
            return "\(m.label): \(MeasureFormat.mm(m.distanceMM))"
        }
        return "Tap two points on the surface."
    }

    private var measurementList: some View {
        List {
            ForEach(session.measurements) { m in
                HStack {
                    Text(m.label).font(Theme.Fonts.body).foregroundStyle(Theme.Colors.textPrimary)
                    Spacer()
                    Text(MeasureFormat.mm(m.distanceMM))
                        .font(Theme.Fonts.numeralSmall).foregroundStyle(Theme.Colors.textPrimary)
                }
                .contentShape(Rectangle())
                .listRowBackground(m.id == session.selectedID ? Theme.Colors.fill : Theme.Colors.surface)
                .listRowSeparatorTint(Theme.Colors.separator)
                .onTapGesture { session.select(m.id) }
                .swipeActions(edge: .trailing) {
                    Button(role: .destructive) { session.delete(m.id) } label: { Text("Delete") }
                    Button {
                        renameText = m.label
                        renameID = m.id
                    } label: { Text("Rename") }
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Theme.Colors.surface)
        .overlay {
            if session.measurements.isEmpty {
                Text("No measurements.").foregroundStyle(Theme.Colors.textSecondary)
            }
        }
    }
}
