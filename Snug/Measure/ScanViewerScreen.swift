import SwiftUI

/// Destination for a tapped scan: full-screen viewer with a resizable bottom panel
/// (Size, Measurements, Notes, Export).
///
/// The panel is part of this view, not a `.sheet`, so it cannot outlive the screen and the
/// viewer above it keeps its gestures. The viewer is inset by the panel's resting height,
/// which keeps the model centred in the visible area.
struct ScanViewerScreen: View {
    private let pushed: Scan

    @Environment(ScanStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @AppStorage("lengthUnit") private var unit = LengthUnit.mm
    @AppStorage("showBoundingBox") private var showBox = true

    @State private var session = MeasureSession()
    @State private var notes = NotesSession()
    @State private var tab: ViewerTab
    @State private var detent: PanelDetent
    @GestureState private var dragOffset: CGFloat = 0

    @State private var renaming = false
    @State private var renameText = ""
    @State private var confirmDelete = false
    @State private var reconstructing = false
    @State private var showMacInfo = false
    @State private var actionError: String?

    init(scan: Scan, tab: ViewerTab = .size, detent: PanelDetent = .half, mode: MeasureMode = .points) {
        pushed = scan
        let session = MeasureSession()
        session.mode = mode
        _session = State(initialValue: session)
        _tab = State(initialValue: tab)
        _detent = State(initialValue: detent)
    }

    /// The store's current value: reflects renames and a finished reconstruction.
    private var scan: Scan { store.current(pushed) }

    var body: some View {
        GeometryReader { geo in
            let bottomInset = geo.safeAreaInsets.bottom
            let heights = PanelDetent.heights(total: geo.size.height, bottomInset: bottomInset)
            let resting = heights[detent] ?? 0
            let live = min(max(resting - dragOffset, heights[.collapsed] ?? 0), heights[.tall] ?? resting)

            ZStack(alignment: .bottom) {
                viewerArea
                    .padding(.bottom, resting)
                panel(height: live, bottomInset: bottomInset, heights: heights)
            }
        }
        .ignoresSafeArea(.container, edges: .bottom)
        .navigationTitle(scan.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar }
        .task { notes.start(scan: scan, measure: session) }
        .task(id: scan.hasModel) { await session.start(scan: scan) }
        .onChange(of: showBox, initial: true) { _, on in session.showBox = on }
        // Measuring and its markers exist only on the Measurements tab.
        .onChange(of: tab, initial: true) { _, t in
            session.measuringActive = t == .measurements
            // Note pins are placed and shown only on the Notes tab.
            session.pinsActive = t == .notes
        }
        // The viewer's drags would otherwise trigger the back swipe; the Back button closes the screen.
        .background { BackSwipeDisabler().frame(width: 0, height: 0) }
        .sheet(isPresented: $showMacInfo) { MacReconstructionInfo(scan: scan) }
        .fullScreenCover(isPresented: $reconstructing, onDismiss: { store.reload() }) {
            ReconstructionView(scan: scan) { reconstructing = false }
        }
        .alert("Rename scan", isPresented: $renaming) {
            TextField("Name", text: $renameText)
            Button("Cancel", role: .cancel) {}
            Button("Save") { rename() }
        }
        .confirmationDialog(ScanRowInfo.deleteTitle(scan), isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { delete() }
        } message: {
            Text("The images, model, measurements and notes are removed from this iPhone.")
        }
        .alert(deleteTitle, isPresented: Binding(get: { session.deleteCandidate != nil },
                                                  set: { if !$0 { session.deleteCandidate = nil } })) {
            Button("Delete", role: .destructive) {
                if let id = session.deleteCandidate { session.delete(id) }
                session.deleteCandidate = nil
            }
            Button("Cancel", role: .cancel) { session.deleteCandidate = nil }
        } message: { Text(deleteMessage) }
        .alert("Not completed", isPresented: Binding(get: { actionError != nil },
                                                      set: { if !$0 { actionError = nil } })) {
            Button("OK") {}
        } message: { Text(actionError ?? "") }
    }

    private var candidate: SnugMeasurement? {
        session.measurements.first { $0.id == session.deleteCandidate }
    }

    private var deleteTitle: String { "Delete measurement \(candidate?.label ?? "")?" }

    private var deleteMessage: String {
        candidate.map { UnitFormat.length(mm: $0.distanceMM, unit: unit) } ?? ""
    }

    // MARK: Viewer

    @ViewBuilder
    private var viewerArea: some View {
        if scan.hasModel {
            ViewerRepresentable(controller: session.viewer)
                .overlay { boxLabels }
                .overlay { pinMarks }
                .overlay {
                    if session.isLoading { ProgressView().tint(Theme.Colors.textSecondary) }
                    if let e = session.loadError {
                        Text(e).foregroundStyle(Theme.Colors.textPrimary).padding().multilineTextAlignment(.center)
                    }
                }
        } else {
            Theme.Colors.background
        }
    }

    /// Width, depth and height labels at box-edge midpoints. Positions come from the viewer's
    /// projection; the labels never take touches.
    private var boxLabels: some View {
        GeometryReader { geo in
            boxLabelContent(width: geo.size.width, height: geo.size.height)
        }
        .allowsHitTesting(false)
    }

    private func boxLabelContent(width: CGFloat, height: CGFloat) -> some View {
        ZStack {
            if showBox, let e = session.extentsMM {
                let values = [e.x, e.z, e.y]
                ForEach(0..<3, id: \.self) { i in
                    if let p = session.labelPoints[i] {
                        Text(UnitFormat.length(mm: values[i], unit: unit))
                            .font(Theme.Fonts.numeralSmall)
                            .foregroundStyle(Theme.Colors.textPrimary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Theme.Colors.surface))
                            .overlay(Capsule().strokeBorder(Theme.Colors.separator, lineWidth: 1))
                            .position(x: min(max(p.x, 40), max(width - 40, 40)),
                                      y: min(max(p.y, 12), max(height - 12, 12)))
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }

    /// Note pins on the Notes tab: map-pin icons with the tip on the pinned point. The selected note's pin
    /// and the point for the next note are larger and in the selected colour. They never take touches.
    private var pinMarks: some View {
        ZStack {
            ForEach(Array(session.pinMarks.enumerated()), id: \.offset) { _, mark in
                let size: CGFloat = mark.highlighted ? 34 : 26
                let color = mark.highlighted ? session.selectedColor : session.regularColor
                Image(systemName: "mappin")
                    .font(.system(size: size, weight: .bold))
                    .foregroundStyle(Color(uiColor: color.uiColor))
                    .shadow(color: Color(uiColor: color.contrast.uiColor), radius: 0.5)
                    .shadow(color: Color(uiColor: color.contrast.uiColor), radius: 0.5)
                    .frame(width: size * 2, height: size * 2, alignment: .bottom)
                    .position(x: mark.point.x, y: mark.point.y - size)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Panel

    private func panel(height: CGFloat, bottomInset: CGFloat, heights: [PanelDetent: CGFloat]) -> some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                Capsule().fill(Theme.Colors.separator).frame(width: 36, height: 5)
                    .padding(.top, 6)
                    .frame(maxWidth: .infinity)
                    .frame(height: 22)
                    .contentShape(Rectangle())
                    .accessibilityElement()
                    .accessibilityLabel("Panel size")
                    .accessibilityAddTraits(.isButton)
                    .onTapGesture { withAnimation(.snappy) { detent = detent.next } }
                    .gesture(dragGesture(heights: heights))
                ThemeSegmented(options: ViewerTab.allCases, selection: tabBinding,
                               title: { $0.title }, label: "Tab")
                    .padding(.horizontal)
            }
            .padding(.bottom, 16)

            ZStack {
                // All tabs stay alive so an export in progress and scroll positions survive a tab switch.
                SizeTab(scan: scan, session: session, unit: $unit, reconstruct: { reconstructing = true },
                        reconstructOnMac: { showMacInfo = true })
                    .tabVisibility(tab == .size)
                MeasurementsTab(scan: scan, session: session, unit: $unit)
                    .tabVisibility(tab == .measurements)
                NotesTab(scan: scan, notes: notes)
                    .tabVisibility(tab == .notes)
                ExportView(scan: scan, embedded: true)
                    .tabVisibility(tab == .export)
            }
            .scrollContentBackground(.hidden)
            .contentMargins(.top, 0, for: .scrollContent)
            .frame(maxHeight: .infinity)
            .padding(.bottom, bottomInset)
        }
        .frame(height: height, alignment: .top)
        .background(Theme.Colors.surface,
                    in: UnevenRoundedRectangle(topLeadingRadius: Theme.Radius.panel, topTrailingRadius: Theme.Radius.panel))
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: Theme.Radius.panel, topTrailingRadius: Theme.Radius.panel))
        .overlay {
            if Theme.palette.panelEdgeWidth > 0 {
                UnevenRoundedRectangle(topLeadingRadius: Theme.Radius.panel, topTrailingRadius: Theme.Radius.panel)
                    .stroke(Theme.palette.controlStyle == .neon ? Theme.Colors.accent : Theme.Colors.separator,
                            lineWidth: Theme.palette.panelEdgeWidth)
            }
        }
        .shadow(color: Theme.Colors.shadow.opacity(Theme.palette.panelShadowOpacity), radius: 10, y: -3)
    }

    private var tabBinding: Binding<ViewerTab> {
        Binding(get: { tab }, set: { newTab in
            tab = newTab
            if detent == .collapsed { withAnimation(.snappy) { detent = .half } }
        })
    }

    private func dragGesture(heights: [PanelDetent: CGFloat]) -> some Gesture {
        // Global space: the grabber moves with the panel, so a translation measured in its own
        // space shrinks as the panel follows the finger and the height oscillates.
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .updating($dragOffset) { value, state, _ in state = value.translation.height }
            .onEnded { value in
                let current = (heights[detent] ?? 0) - value.predictedEndTranslation.height
                let target = PanelDetent.nearest(to: current, heights: heights)
                withAnimation(.snappy) { detent = target }
            }
    }

    // MARK: Toolbar and actions

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {
            if scan.hasModel {
                Button {
                    showBox.toggle()
                } label: {
                    Image(systemName: showBox ? "cube.fill" : "cube")
                }
                .accessibilityLabel(showBox ? "Hide bounding box" : "Show bounding box")
            }
            Button("Rename", systemImage: "pencil") {
                renameText = scan.metadata.name ?? ""
                renaming = true
            }
            Menu {
                if scan.imageCount > 0 && !scan.hasModel {
                    Button("Reconstruct", systemImage: "wand.and.stars") { reconstructing = true }
                }
                if scan.imageCount > 0 {
                    Button("Reconstruct on a Mac", systemImage: "desktopcomputer") { showMacInfo = true }
                }
                Button("Delete", systemImage: "trash", role: .destructive) { confirmDelete = true }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("More")
        }
    }

    private func rename() {
        let trimmed = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try store.update(scan) { $0.name = trimmed.isEmpty ? nil : trimmed }
        } catch {
            actionError = "The name could not be saved: \(error.localizedDescription)"
        }
    }

    private func delete() {
        do {
            try store.delete(scan)
            dismiss()
        } catch {
            actionError = "The scan could not be deleted: \(error.localizedDescription)"
        }
    }
}

enum ViewerTab: String, CaseIterable, Identifiable {
    case size, measurements, notes, export
    var id: String { rawValue }
    var title: String {
        switch self {
        case .size: "Size"
        case .measurements: "Measure"
        case .notes: "Notes"
        case .export: "Export"
        }
    }
}

/// Resting heights of the bottom panel.
enum PanelDetent: CaseIterable, Hashable {
    case collapsed, half, tall

    /// Grabber row, tab row and padding.
    static let headerHeight: CGFloat = 92

    var next: PanelDetent {
        switch self {
        case .collapsed: .half
        case .half: .tall
        case .tall: .collapsed
        }
    }

    /// `total` includes the bottom safe area.
    static func heights(total: CGFloat, bottomInset: CGFloat) -> [PanelDetent: CGFloat] {
        [.collapsed: headerHeight + bottomInset,
         .half: max(total * 0.45, headerHeight + bottomInset + 120),
         .tall: max(total * 0.75, headerHeight + bottomInset + 240)]
    }

    static func nearest(to height: CGFloat, heights: [PanelDetent: CGFloat]) -> PanelDetent {
        allCases.min { abs((heights[$0] ?? 0) - height) < abs((heights[$1] ?? 0) - height) } ?? .half
    }
}

private extension View {
    /// Shown and touchable only when `visible`; stays in the hierarchy either way.
    func tabVisibility(_ visible: Bool) -> some View {
        opacity(visible ? 1 : 0)
            .allowsHitTesting(visible)
            .accessibilityHidden(!visible)
    }
}

/// Turns off the navigation back swipe (edge and, on iOS 26+, content swipe) while the screen is shown,
/// and restores the previous state when it goes away.
struct BackSwipeDisabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController {
        private var saved: [(recognizer: UIGestureRecognizer, wasEnabled: Bool)] = []

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            disable()
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            restore()
        }

        func disable() {
            guard saved.isEmpty, let nav = navigationController else { return }
            var list: [UIGestureRecognizer?] = [nav.interactivePopGestureRecognizer]
            if #available(iOS 26.0, *) { list.append(nav.interactiveContentPopGestureRecognizer) }
            for g in list.compactMap({ $0 }) {
                saved.append((g, g.isEnabled))
                g.isEnabled = false
            }
        }

        func restore() {
            for s in saved { s.recognizer.isEnabled = s.wasEnabled }
            saved = []
        }
    }
}
