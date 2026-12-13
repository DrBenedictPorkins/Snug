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
        didSet { made?.setBoxVisible(showBox); updateLabels() }
    }
    /// Measuring is possible and markers are drawn only while this is true. Turning it off discards a
    /// half-made measurement.
    var measuringActive = true {
        didSet {
            guard measuringActive != oldValue else { return }
            if !measuringActive { discardInProgress() }
            updatePlacement()
            refresh()
            refreshHighlights()
        }
    }

    /// A note pin to draw. World space, metres.
    struct Pin: Equatable {
        var point: SIMD3<Float>
        var highlighted: Bool
    }
    /// While true (the Notes tab), a tap on the model goes to `onPinTap` instead of measuring, and note pins
    /// are shown.
    var pinsActive = false {
        didSet {
            guard pinsActive != oldValue else { return }
            updatePlacement()
            drawPins()
        }
    }
    /// Receives taps on the model while `pinsActive`.
    @ObservationIgnored var onPinTap: ((SIMD3<Float>) -> Void)?
    @ObservationIgnored private var pins: [Pin] = []

    /// A note pin's screen position (view space), where the map-pin icon's tip goes.
    struct PinMark: Equatable {
        var point: CGPoint
        var highlighted: Bool
    }
    /// Pins on screen, drawn by the screen as map-pin icons over the viewer. Empty off the Notes tab.
    private(set) var pinMarks: [PinMark] = []

    /// Pins shown now: every pin on the Notes tab, none elsewhere.
    var visiblePins: [Pin] { pinsActive ? pins : [] }

    /// Sets the note pins; they are shown only while `pinsActive`.
    func showPins(_ list: [Pin]) {
        pins = list
        drawPins()
    }

    /// Re-projects the visible pins. Only writes when a value changed.
    private func drawPins() {
        var next: [PinMark] = []
        let shown = visiblePins
        if let viewer = made, !shown.isEmpty {
            next = zip(shown, viewer.project(shown.map(\.point))).compactMap { pin, p in
                p.map { PinMark(point: $0, highlighted: pin.highlighted) }
            }
        }
        if next != pinMarks { pinMarks = next }
    }

    private func updatePlacement() {
        made?.setPlacement(tap: measuringActive || pinsActive, hold: measuringActive)
    }

    /// Colours measurements are drawn in; also used for the swatch beside each list row.
    private(set) var regularColor = MeasureColor.defaultRegular
    private(set) var selectedColor = MeasureColor.defaultSelected
    /// Measurement awaiting delete confirmation after a press and hold.
    var deleteCandidate: UUID?
    /// An end point being dragged, with the mesh point under the finger. nil when idle or off the mesh.
    private(set) var adjusting: (ref: HandleRef, point: SIMD3<Float>)?

    /// Measurements as drawn and listed: the stored ones with the dragged end point applied.
    var displayMeasurements: [SnugMeasurement] {
        guard let adj = adjusting, case .measurement(let id, let end) = adj.ref,
              let i = measurements.firstIndex(where: { $0.id == id }) else { return measurements }
        var out = measurements
        let m = measurements[i]
        out[i] = SnugMeasurement(id: m.id, label: m.label,
                                 pointA: end == .a ? adj.point : m.pointA,
                                 pointB: end == .b ? adj.point : m.pointB)
        return out
    }

    private var displayPending: SIMD3<Float>? {
        if let adj = adjusting, case .pending = adj.ref { return adj.point }
        return pending
    }

    /// Points: two taps. Faces: two taps on flat faces. Switching clears any half-made measurement.
    var mode = MeasureMode.points {
        didSet { if mode != oldValue { modeChanged() } }
    }
    private(set) var flow = FacesFlow()
    /// Face fitting state: built once per loaded model, off the main actor.
    enum FitterState {
        case idle, building, ready(FaceFitter), failed
    }
    private(set) var fitterState = FitterState.idle
    /// The first face of a face-to-face measurement in progress.
    private(set) var firstFace: FaceHighlight?
    @ObservationIgnored private var firstFaceFit: FittedFace?
    @ObservationIgnored private var deferredTap: SIMD3<Float>?
    @ObservationIgnored private var faceEpoch = 0
    @ObservationIgnored private var fitTask: Task<Void, Never>?
    /// Highlights of saved face measurements; an empty list means the refit found nothing.
    @ObservationIgnored private var faceHighlights: [UUID: [FaceHighlight]] = [:]

    /// Created on first use, not in init: SwiftUI builds the screen's initial state value again whenever the
    /// screen struct is re-created and discards it. A viewer made there is a second RealityKit view with no
    /// size and no window, and while one exists RealityKit stops drawing the visible one.
    var viewer: ViewerController {
        if let made { return made }
        let v = ViewerController()
        made = v
        return v
    }
    /// The viewer if one exists. State changes on a session that never showed a model must not create one.
    @ObservationIgnored private var made: ViewerController?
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
        viewer.onViewChange = { [weak self] in
            self?.updateLabels()
            self?.drawPins()
        }
        viewer.onLongPress = { [weak self] p in self?.longPress(at: p) }
        viewer.classifyHold = { [weak self] p in
            self?.classifyHold(at: p) ?? ViewerController.HoldClass(handle: nil, nearMeasurement: false)
        }
        viewer.onAdjust = { [weak self] e in self?.adjust(e) }
        updatePlacement()
        drawPins()
        isLoading = true
        do {
            try await viewer.load(url: scan.modelURL)
            modelLoaded = true
            if let b = viewer.worldBounds {
                extentsMM = BoxGeometry.extentsMM(min: b.min, max: b.max)
            }
            viewer.setBoxVisible(showBox)
            viewer.markerColors = (regularColor, selectedColor)
            buildFitter(url: scan.modelURL)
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
        if showBox, let viewer = made, let b = viewer.worldBounds {
            let a = BoxGeometry.labelAnchors(min: b.min, max: b.max)
            next = viewer.project([a.width, a.depth, a.height])
        }
        if next != labelPoints { labelPoints = next }
    }

    func pick(_ point: SIMD3<Float>) {
        if pinsActive {
            onPinTap?(point)
            return
        }
        guard measuringActive else { return }
        if mode == .faces {
            pickFace(point)
            return
        }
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

    func setColors(regular: MeasureColor, selected: MeasureColor) {
        regularColor = regular
        selectedColor = selected
        made?.markerColors = (regular, selected)
    }

    /// Press and hold at a view-space point: selects the nearest measurement within reach and asks for
    /// confirmation to delete it; on the pending first point it clears the point. Elsewhere nothing happens.
    /// Screen-space positions of every measurement's end points and of the pending point.
    private func projectedTargets() -> (candidates: [MeasureHit.Candidate], pending: CGPoint?) {
        var world: [SIMD3<Float>] = []
        for m in measurements { world += [m.pointA, m.pointB] }
        if let pending { world.append(pending) }
        let projected = viewer.project(world)
        let candidates = measurements.enumerated().map { i, m in
            MeasureHit.Candidate(id: m.id, a: projected[2 * i], b: projected[2 * i + 1])
        }
        return (candidates, pending == nil ? nil : projected[2 * measurements.count])
    }

    /// What a hold that starts at `point` is on: a draggable end point, and whether it is near any measurement.
    func classifyHold(at point: CGPoint) -> ViewerController.HoldClass {
        let t = projectedTargets()
        let selectedHandles = t.candidates.first { $0.id == selectedID }.flatMap { c -> MeasureHit.Selected? in
            guard let m = measurements.first(where: { $0.id == c.id }), MeasureAdjust.isAdjustable(m) else { return nil }
            return MeasureHit.Selected(id: c.id, a: c.a, b: c.b)
        }
        let handle = MeasureHit.handle(at: point, selected: selectedHandles, pending: t.pending)
        let near = MeasureHit.target(at: point, candidates: t.candidates, pending: t.pending) != nil
        return ViewerController.HoldClass(handle: handle, nearMeasurement: near || handle != nil)
    }

    /// Live drag of an end point; on release over the mesh the measurement is replaced and saved.
    func adjust(_ event: ViewerController.AdjustEvent) {
        switch event {
        case .moved(let ref, let hit):
            adjusting = hit.map { (ref, $0) }
            refresh()
        case .cancelled:
            adjusting = nil
            refresh()
        case .ended(let ref, let hit):
            adjusting = nil
            if let hit {
                switch ref {
                case .pending:
                    pending = hit
                case .measurement(let id, let end):
                    if let i = measurements.firstIndex(where: { $0.id == id }) {
                        let m = measurements[i]
                        measurements[i] = SnugMeasurement(id: m.id, label: m.label,
                                                          pointA: end == .a ? hit : m.pointA,
                                                          pointB: end == .b ? hit : m.pointB)
                        save()
                    }
                }
            }
            refresh()
        }
    }

    func longPress(at point: CGPoint) {
        let t = projectedTargets()
        let candidates = t.candidates
        let pendingPoint = t.pending
        switch MeasureHit.target(at: point, candidates: candidates, pending: pendingPoint) {
        case .measurement(let id):
            selectedID = id
            refresh()
            deleteCandidate = id
        case .pending:
            clearPending()
        case nil:
            break
        }
    }

    func select(_ id: UUID) {
        selectedID = (selectedID == id) ? nil : id
        refresh()
        refreshHighlights()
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
        faceHighlights[id] = nil
        if selectedID == id { selectedID = nil }
        save()
        refresh()
        refreshHighlights()
    }

    func clearPending() {
        pending = nil
        refresh()
    }

    // MARK: Faces

    private func buildFitter(url: URL) {
        guard case .idle = fitterState else { return }
        fitterState = .building
        Task { [weak self] in
            do {
                let mpu = Double(try await MeshExporter.metersPerUnit(of: url))
                let fitter = try await Task.detached(priority: .userInitiated) {
                    FaceFitter(mesh: try MeshLoader.load(url: url, metersPerUnit: mpu))
                }.value
                self?.fitterReady(fitter)
            } catch {
                self?.fitterFailed()
            }
        }
    }

    private func fitterReady(_ fitter: FaceFitter) {
        fitterState = .ready(fitter)
        flow.fitterReady()
        if let tap = deferredTap {
            deferredTap = nil
            runFit(tap, fitter)
        }
        refreshHighlights()
    }

    private func fitterFailed() {
        fitterState = .failed
        if deferredTap != nil {
            deferredTap = nil
            _ = flow.apply(.unavailable)
        }
    }

    private func modeChanged() {
        discardInProgress()
        refresh()
        refreshHighlights()
    }

    /// Drops a half-made measurement: the pending first point, or the first face and any fit in flight.
    private func discardInProgress() {
        faceEpoch += 1
        pending = nil
        adjusting = nil
        firstFace = nil
        firstFaceFit = nil
        deferredTap = nil
        flow.reset()
    }

    private func pickFace(_ point: SIMD3<Float>) {
        switch fitterState {
        case .idle, .building:
            deferredTap = point
            _ = flow.apply(.notReady)
        case .failed:
            _ = flow.apply(.unavailable)
        case .ready(let fitter):
            runFit(point, fitter)
        }
    }

    /// Fits off the main actor. Taps are handled in order.
    private func runFit(_ point: SIMD3<Float>, _ fitter: FaceFitter) {
        let previous = fitTask
        let epoch = faceEpoch
        fitTask = Task { [weak self] in
            await previous?.value
            let face = await Task.detached { fitter.fit(seed: SIMD3<Double>(point)) }.value
            self?.handleFit(face, fitter: fitter, epoch: epoch)
        }
    }

    private func handleFit(_ face: FittedFace?, fitter: FaceFitter, epoch: Int) {
        guard epoch == faceEpoch, mode == .faces else { return }
        let outcome: FaceTapOutcome = face.map { $0.isTooSmall ? .tooSmall : .face } ?? .noSurface
        switch flow.apply(outcome) {
        case .storeFirst:
            firstFaceFit = face
            firstFace = face.map { FaceHighlight.make($0, mesh: fitter.mesh) }
        case .createMeasurement:
            if let a = firstFaceFit, let b = face { createFaceMeasurement(a, b, fitter: fitter) }
            firstFaceFit = nil
            firstFace = nil
        case .none:
            break
        }
        refreshHighlights()
    }

    private func createFaceMeasurement(_ a: FittedFace, _ b: FittedFace, fitter: FaceFitter) {
        let label = MeasureLabels.nextLabel(existing: measurements.map(\.label), mode: .faces)
        let m = SnugMeasurement(label: label, faceToFace: FaceToFace(a: a, b: b))
        measurements.append(m)
        faceHighlights[m.id] = [FaceHighlight.make(a, mesh: fitter.mesh), FaceHighlight.make(b, mesh: fitter.mesh)]
        selectedID = m.id
        save()
        refresh()
    }

    /// Shows the face in progress and the faces of the selected face measurement. A saved measurement's
    /// faces are refitted from its stored points; when that finds nothing only the line is shown.
    private func refreshHighlights() {
        var list: [FaceHighlight] = []
        if let firstFace { list.append(firstFace) }
        if let id = selectedID, let m = measurements.first(where: { $0.id == id }), m.kind == .faces {
            if let cached = faceHighlights[id] {
                list += cached
            } else if case .ready(let fitter) = fitterState {
                refit(m, fitter: fitter)
            }
        }
        made?.showFaceHighlights(measuringActive ? list : [])
    }

    private func refit(_ m: SnugMeasurement, fitter: FaceFitter) {
        faceHighlights[m.id] = []   // placeholder: no second refit while this one runs
        let a = SIMD3<Double>(m.pointA), b = SIMD3<Double>(m.pointB)
        Task { [weak self] in
            let pair = await Task.detached { (fitter.fit(seed: a), fitter.fit(seed: b)) }.value
            guard let self else { return }
            if let fa = pair.0, let fb = pair.1 {
                self.faceHighlights[m.id] = [FaceHighlight.make(fa, mesh: fitter.mesh), FaceHighlight.make(fb, mesh: fitter.mesh)]
            }
            self.refreshHighlights()
        }
    }

    /// Lines for the status row: one headline, then secondary detail lines.
    func statusLines(unit: LengthUnit) -> [String] {
        if let e = statusError { return [e] }
        if mode == .faces {
            if flow.message != .tapFirst && flow.message != .tapSecond { return [flow.statusText] }
            if flow.hasFirst { return [flow.statusText] }
        } else if pending != nil {
            return ["Tap the second point, or hold and drag."]
        }
        if let id = selectedID, let m = displayMeasurements.first(where: { $0.id == id }) {
            return ["\(m.label): \(UnitFormat.length(mm: m.distanceMM, unit: unit))"]
                + MeasureRowText.details(for: m, unit: unit)
        }
        return [mode == .faces ? flow.statusText : "Tap a point, or hold and drag for precise placement."]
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
        if measuringActive {
            made?.showMarkers(measurements: displayMeasurements, pending: displayPending, selected: selectedID)
        } else {
            made?.showMarkers(measurements: [], pending: nil, selected: nil)
        }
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
