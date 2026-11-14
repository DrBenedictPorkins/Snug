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

    @ObservationIgnored let viewer = ViewerController()
    @ObservationIgnored private var scan: Scan?

    func start(scan: Scan) async {
        guard self.scan == nil else { return }
        self.scan = scan
        do {
            measurements = try MeasurementFile.load(from: scan.measurementsURL)
        } catch {
            statusError = "measurements.json could not be read: \(error.localizedDescription)"
        }
        guard scan.hasModel else { return }
        viewer.onPick = { [weak self] p in self?.pick(p) }
        isLoading = true
        do {
            try await viewer.load(url: scan.modelURL)
        } catch {
            loadError = "model.usdz could not be loaded: \(error.localizedDescription)"
        }
        isLoading = false
        refresh()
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

private struct ViewerRepresentable: UIViewRepresentable {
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
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ZStack {
                    ViewerRepresentable(controller: session.viewer)
                    if session.isLoading { ProgressView().tint(.white) }
                    if let e = session.loadError {
                        Text(e).foregroundStyle(.white).padding().multilineTextAlignment(.center)
                    }
                }
                .frame(maxHeight: .infinity)
                statusBar
                measurementList.frame(height: 200)
            }
        }
        .navigationTitle("Measure")
        .navigationBarTitleDisplayMode(.inline)
        .task { await session.start(scan: scan) }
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
            Text(statusText).font(.callout.monospacedDigit())
            Spacer()
            if session.pending != nil {
                Button("Clear point") { session.clearPending() }.font(.callout)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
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
                    Text(m.label)
                    Spacer()
                    Text(MeasureFormat.mm(m.distanceMM)).monospacedDigit()
                }
                .contentShape(Rectangle())
                .listRowBackground(m.id == session.selectedID ? Color.accentColor.opacity(0.2) : nil)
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
        .overlay {
            if session.measurements.isEmpty {
                Text("No measurements.").foregroundStyle(.secondary)
            }
        }
    }
}
