import RealityKit
import UIKit
import simd

/// ARView subclass that reports layout so the model can be framed once the size is known.
final class ViewerARView: ARView {
    var onLayout: (() -> Void)?
    /// The controller that owns this view; lets tests reach the viewer from the view hierarchy.
    weak var owner: ViewerController?
    /// Called when the light/dark appearance changes and once when the view joins a window.
    var onAppearanceChange: (() -> Void)?

    private var observing = false

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if !observing {
            observing = true
            registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: ViewerARView, _) in
                view.onAppearanceChange?()
            }
        }
        if window != nil { onAppearanceChange?() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }
}

/// Non-AR RealityKit viewer with an orbit camera and mesh-accurate picking.
///
/// ARView (cameraMode .nonAR) is used rather than RealityView because
/// `ARView.hitTest(_:query:mask:)` converts a view point to a ray and casts it
/// against collision shapes in one call, and the camera entity stays under our
/// control for orbit/zoom/pan.
///
/// Points are reported in world space, which is metres: the anchor sits at the
/// origin and the model root is never moved. The root itself may carry a scale
/// (RealityKit applies the file's metersPerUnit there), so root-local space is
/// NOT metres and must not be used for measurement.
@MainActor
final class ViewerController: NSObject, UIGestureRecognizerDelegate {
    enum LoadError: Error, LocalizedError {
        case noGeometry
        var errorDescription: String? { "The file contains no mesh geometry." }
    }

    let arView = ViewerARView(frame: .zero)
    /// Called with a world-space point (metres) for each tap that hits the mesh.
    var onPick: ((SIMD3<Float>) -> Void)?
    /// Called after the camera moves or the view is laid out. Used to re-project overlay labels.
    var onViewChange: (() -> Void)?
    /// World-space (metres) bounds of the loaded model. nil until a model is loaded.
    private(set) var worldBounds: (min: SIMD3<Float>, max: SIMD3<Float>)?

    private let anchor = AnchorEntity(world: .zero)
    private let cameraEntity = PerspectiveCamera()
    private let overlay = Entity()
    private let previewEntity = Entity()
    private let highlightEntity = Entity()
    private var highlights: [FaceHighlight] = []
    private let boxEntity = Entity()
    private var modelRoot: Entity?
    private var orbit = OrbitCamera()
    private var boundsRadius: Float = 1
    private var boundsCenter: SIMD3<Float> = .zero
    private var needsFraming = false
    private let verticalFOV: Float = 45 * .pi / 180
    private var lastMarkers: (measurements: [SnugMeasurement], pending: SIMD3<Float>?, selected: UUID?)?
    /// Colours for regular and selected measurements. Setting them redraws the markers.
    var markerColors = (regular: MeasureColor.defaultRegular, selected: MeasureColor.defaultSelected) {
        didSet {
            redrawMarkers()
            redrawHighlights()
        }
    }
    /// Called with a view-space point when the person holds still on or near a measurement (delete prompt).
    var onLongPress: ((CGPoint) -> Void)?

    /// What is under a touch that starts a hold: the end point handle (if any) and whether it is near
    /// any measurement. Supplied by the session, which knows the measurements.
    struct HoldClass {
        var handle: HandleRef?
        var nearMeasurement: Bool
    }
    var classifyHold: ((CGPoint) -> HoldClass)?

    enum AdjustEvent {
        /// `hit` is the mesh point under the finger, nil when the finger is off the mesh.
        case moved(HandleRef, SIMD3<Float>?)
        case ended(HandleRef, SIMD3<Float>?)
        case cancelled(HandleRef)
    }
    /// Events for dragging an existing end point. Placing a new point goes through `onPick`.
    var onAdjust: ((AdjustEvent) -> Void)?

    private enum PlaceMode { case new, handle(HandleRef) }
    private enum HoldState { case idle, waiting(CGPoint, HandleRef?), active(PlaceMode), finished }
    private var holdState = HoldState.idle
    private var holdTask: Task<Void, Never>?
    /// Candidate point shown while placing a new point.
    private var previewPoint: SIMD3<Float>?
    private(set) var loupe: LoupeView?
    /// Point placement recognisers. Disabled while measuring is off; orbit, move and pinch stay on.
    private let tap = UITapGestureRecognizer()
    private let hold = UILongPressGestureRecognizer()

    /// Number of viewers created in this process. Lets a test check that none is made by accident.
    private(set) static var createdCount = 0

    override init() {
        super.init()
        Self.createdCount += 1
        arView.owner = self
        arView.cameraMode = .nonAR
        arView.automaticallyConfigureSession = false
        applyAppearance()
        arView.environment.lighting.intensityExponent = 1

        cameraEntity.camera = PerspectiveCameraComponent(
            near: 0.001, far: 100, fieldOfViewInDegrees: 45)
        let light = DirectionalLight()
        light.light.intensity = 3000
        cameraEntity.addChild(light)
        anchor.addChild(cameraEntity)
        arView.scene.addAnchor(anchor)

        arView.onAppearanceChange = { [weak self] in self?.applyAppearance() }
        arView.onLayout = { [weak self] in
            guard let self else { return }
            self.frameIfNeeded()
            // Deferred: layout can run inside a SwiftUI update, where state must not change.
            Task { @MainActor [weak self] in self?.onViewChange?() }
        }

        let orbitPan = UIPanGestureRecognizer(target: self, action: #selector(handleOrbit(_:)))
        orbitPan.maximumNumberOfTouches = 1
        let movePan = UIPanGestureRecognizer(target: self, action: #selector(handleMove(_:)))
        movePan.minimumNumberOfTouches = 2
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        tap.addTarget(self, action: #selector(handleTap(_:)))
        // One hold recogniser (0.15 s, finger within 10 pt) drives loupe placement, handle dragging and the
        // delete prompt; the rule is `GestureRule`. Arrangement:
        // - a quick one-finger drag moves more than 10 pt before 0.15 s, so the hold recogniser fails and the
        //   orbit pan wins, as before;
        // - the tap waits for the hold recogniser to fail: a release before 0.15 s picks a point as before,
        //   a touch that becomes a hold never also drops a point;
        // - the hold is exclusive with the pans and pinch (see the delegate), so once it has begun the
        //   camera does not move while the finger drags the point.
        hold.addTarget(self, action: #selector(handleHold(_:)))
        hold.minimumPressDuration = GestureRule.holdDelay
        hold.allowableMovement = GestureRule.slop
        hold.numberOfTouchesRequired = 1
        tap.require(toFail: hold)
        for g in [orbitPan, movePan, pinch, tap, hold] as [UIGestureRecognizer] {
            g.delegate = self
            arView.addGestureRecognizer(g)
        }
    }

    /// Turns tap and hold (point placement, handle drag, delete prompt) on or off. Turning them off
    /// cancels a hold in progress, which closes the loupe.
    func setMeasuringEnabled(_ on: Bool) {
        setPlacement(tap: on, hold: on)
    }

    /// Tap reports a mesh point through `onPick`; hold drives loupe placement, handle drag and the delete
    /// prompt. Placing a note pin uses the tap alone.
    func setPlacement(tap tapOn: Bool, hold holdOn: Bool) {
        tap.isEnabled = tapOn
        hold.isEnabled = holdOn
    }

    /// Whether the tap recogniser is on. Used by tests.
    var isTapEnabled: Bool { tap.isEnabled }

    /// Whether tap and hold are on. Used by tests.
    var isMeasuringEnabled: Bool { tap.isEnabled && hold.isEnabled }

    /// Number of marker entities in the main view. Used by tests.
    var markerEntityCount: Int { overlay.children.count }

    // MARK: Loading

    /// Loads the USDZ, builds triangle-mesh collision for every ModelEntity and frames the bounds.
    func load(url: URL) async throws {
        let root = try await Entity(contentsOf: url)
        var meshEntities: [ModelEntity] = []
        collectModelEntities(root, into: &meshEntities)
        guard !meshEntities.isEmpty else { throw LoadError.noGeometry }

        for entity in meshEntities {
            guard let mesh = entity.model?.mesh else { continue }
            // Triangle-accurate shape; not generateCollisionShapes (convex hull).
            let shape = try await ShapeResource.generateStaticMesh(from: mesh)
            entity.components.set(CollisionComponent(shapes: [shape], mode: .default, filter: .default))
        }

        let bounds = root.visualBounds(relativeTo: nil)
        boundsCenter = bounds.center
        boundsRadius = max(bounds.boundingRadius, 1e-3)

        anchor.addChild(root)
        anchor.addChild(overlay)
        anchor.addChild(previewEntity)
        anchor.addChild(highlightEntity)
        worldBounds = (bounds.min, bounds.max)
        buildBox(into: boxEntity, min: bounds.min, max: bounds.max)
        anchor.addChild(boxEntity)
        modelRoot = root
        needsFraming = true
        frameIfNeeded()
    }

    /// Creates the loupe the first time a point is placed. It is a second RealityKit view, so it is not
    /// created while the screen only shows the model. Its scene holds clones, which share mesh and
    /// material resources with the originals.
    private func ensureLoupe() {
        guard loupe == nil, let root = modelRoot, let bounds = worldBounds else { return }
        let l = LoupeView()
        l.install(model: root.clone(recursive: true))
        buildBox(into: l.box, min: bounds.min, max: bounds.max)
        l.box.isEnabled = boxEntity.isEnabled
        arView.addSubview(l)
        loupe = l
        applyAppearance()
    }

    private func collectModelEntities(_ entity: Entity, into out: inout [ModelEntity]) {
        if let m = entity as? ModelEntity, m.model != nil { out.append(m) }
        for child in entity.children { collectModelEntities(child, into: &out) }
    }

    private func frameIfNeeded() {
        guard needsFraming, arView.bounds.width > 0, arView.bounds.height > 0 else { return }
        needsFraming = false
        orbit.frame(center: boundsCenter, radius: boundsRadius, verticalFOV: verticalFOV,
                    aspect: Float(arView.bounds.width / arView.bounds.height))
        applyCamera()
    }

    private func applyCamera() {
        cameraEntity.look(at: orbit.target, from: orbit.position, relativeTo: nil)
        let planes = orbit.clipPlanes(radius: boundsRadius)
        cameraEntity.camera = PerspectiveCameraComponent(
            near: planes.near, far: planes.far, fieldOfViewInDegrees: verticalFOV * 180 / .pi)
        onViewChange?()
    }

    // MARK: Appearance

    /// RealityKit takes plain colours, so the dynamic theme colours are resolved against the
    /// view's current traits and applied again whenever the appearance changes.
    private func resolved(_ color: UIColor) -> UIColor { color.resolvedColor(with: arView.traitCollection) }

    private var boxColor: UIColor { resolved(Theme.UIColors.accent) }

    private func applyAppearance() {
        arView.environment.background = .color(resolved(Theme.UIColors.background))
        let material = UnlitMaterial(color: boxColor)
        for box in [boxEntity] + (loupe.map { [$0.box] } ?? []) {
            for child in box.children { (child as? ModelEntity)?.model?.materials = [material] }
        }
        loupe?.renderView.environment.background = .color(resolved(Theme.UIColors.background))
        redrawMarkers()
        redrawPreview()
        redrawHighlights()
    }

    private func redrawMarkers() {
        if let m = lastMarkers { showMarkers(measurements: m.measurements, pending: m.pending, selected: m.selected) }
    }

    // MARK: Bounding box

    /// Thin wireframe at the model's world bounds (metres). Children of the anchor, never of the model root.
    private func buildBox(into parent: Entity, min lo: SIMD3<Float>, max hi: SIMD3<Float>) {
        parent.removeAllChildren()
        let radius = boundsRadius * 0.003
        for (a, b) in BoxGeometry.edges(min: lo, max: hi) {
            let seg = ModelSpace.segment(from: a, to: b)
            guard seg.length > 0 else { continue }
            let e = ModelEntity(mesh: .generateCylinder(height: seg.length, radius: radius),
                                materials: [UnlitMaterial(color: boxColor)])
            e.position = seg.center
            e.orientation = seg.rotation
            parent.addChild(e)
        }
    }

    func setBoxVisible(_ visible: Bool) {
        boxEntity.isEnabled = visible
        loupe?.box.isEnabled = visible
    }

    /// View-space projection of world points (metres). nil for a point that cannot be projected.
    func project(_ points: [SIMD3<Float>]) -> [CGPoint?] {
        points.map { arView.project($0) }
    }

    // MARK: Markers

    /// Markers are drawn without a depth test (`UnlitMaterial.readsDepth = false`, iOS 18) and sorted after
    /// the model with `ModelSortGroupComponent`, so a line that runs through the model, or a point on its
    /// far side, is still visible. Orders: 1 line dashes, 2 end-point ring, 3 end-point fill.
    private let markerSortGroup = ModelSortGroup()

    /// Unit-size meshes shared by every marker entity; size comes from the entity scale. Generating a mesh per
    /// dash and per end point made a redraw cost tens of milliseconds, too slow for a live drag.
    private let unitCylinder = MeshResource.generateCylinder(height: 1, radius: 1)
    private let unitSphere = MeshResource.generateSphere(radius: 1)
    private var markerMaterials: [UInt32: UnlitMaterial] = [:]

    private func markerMaterial(_ color: MeasureColor) -> UnlitMaterial {
        if let m = markerMaterials[color.hex] { return m }
        var material = UnlitMaterial(color: color.uiColor)
        material.readsDepth = false
        material.writesDepth = false
        markerMaterials[color.hex] = material
        return material
    }

    private func markerEntity(_ mesh: MeshResource, color: MeasureColor, scale: SIMD3<Float>, order: Int32) -> ModelEntity {
        let e = ModelEntity(mesh: mesh, materials: [markerMaterial(color)])
        e.scale = scale
        e.components.set(ModelSortGroupComponent(group: markerSortGroup, order: order))
        return e
    }

    private func markerPoint(at p: SIMD3<Float>, color: MeasureColor, scale: Float, into parent: Entity) {
        let r = boundsRadius * 0.010 * scale
        let ring = markerEntity(unitSphere, color: color.contrast, scale: SIMD3(repeating: r * 1.5), order: 2)
        ring.position = p
        parent.addChild(ring)
        let fill = markerEntity(unitSphere, color: color, scale: SIMD3(repeating: r), order: 3)
        fill.position = p
        parent.addChild(fill)
    }

    /// Redraws markers. Points are world space (metres); the overlay is a child of the anchor.
    /// A regular measurement is a thin dashed line (its colour alternating with a contrasting white or
    /// black) with small ringed end points. The selected one is thicker and larger, and uses the selected colour.
    func showMarkers(measurements: [SnugMeasurement], pending: SIMD3<Float>?, selected: UUID?) {
        lastMarkers = (measurements, pending, selected)
        drawMarkers(into: overlay, measurements: measurements, pending: pending, selected: selected)
        // The loupe has its own copy so the markers appear magnified too. Clones share mesh and material.
        if let loupe {
            loupe.overlay.removeAllChildren()
            // Marker sizes are world sizes; shrunk by the zoom here so a marker is no larger in the loupe than
            // in the main view and does not hide what is being aimed at. A dash keeps its length.
            let k = Float(1 / LoupeView.zoom)
            for child in overlay.children {
                let copy = child.clone(recursive: true)
                let sc = copy.scale
                copy.scale = (sc.x == sc.y && sc.y == sc.z) ? sc * k : SIMD3(sc.x * k, sc.y, sc.z * k)
                loupe.overlay.addChild(copy)
            }
        }
    }

    private func drawMarkers(into overlay: Entity, measurements: [SnugMeasurement], pending: SIMD3<Float>?,
                             selected: UUID?) {
        overlay.removeAllChildren()
        let dashLength = boundsRadius * 0.05

        for m in measurements {
            let isSelected = m.id == selected
            let color = isSelected ? markerColors.selected : markerColors.regular
            let scale: Float = isSelected ? 1.7 : 1
            let lineR = boundsRadius * 0.003 * scale
            let delta = m.pointB - m.pointA
            let length = simd_length(delta)
            if length > 0 {
                let dir = delta / length
                for d in DashLayout.dashes(length: length, dash: dashLength) {
                    let seg = ModelSpace.segment(from: m.pointA + dir * d.start, to: m.pointA + dir * d.end)
                    guard seg.length > 0 else { continue }
                    let shade = d.primary ? color : color.contrast
                    let e = markerEntity(unitCylinder, color: shade, scale: [lineR, seg.length, lineR], order: 1)
                    e.position = seg.center
                    e.orientation = seg.rotation
                    overlay.addChild(e)
                }
            }
            markerPoint(at: m.pointA, color: color, scale: scale, into: overlay)
            markerPoint(at: m.pointB, color: color, scale: scale, into: overlay)
        }
        if let pending { markerPoint(at: pending, color: markerColors.selected, scale: 1.7, into: overlay) }
    }

    /// The candidate point while placing is its own pair of entities per scene, so a drag update does not
    /// rebuild every measurement.
    private func drawPreview(into parent: Entity) {
        parent.removeAllChildren()
        guard let p = previewPoint else { return }
        markerPoint(at: p, color: markerColors.selected, scale: 1.7, into: parent)
    }

    // MARK: Face highlights

    /// Translucent overlay on fitted faces, in the selected colour. Drawn from the face's own triangles,
    /// lifted off the surface along the face normal so it does not z-fight, and depth-tested so it is hidden
    /// where the model hides it.
    func showFaceHighlights(_ list: [FaceHighlight]) {
        highlights = list
        redrawHighlights()
    }

    private func redrawHighlights() {
        highlightEntity.removeAllChildren()
        let lift = boundsRadius * 0.004
        let color = markerColors.selected.uiColor.withAlphaComponent(0.6)
        for h in highlights where !h.corners.isEmpty {
            var d = MeshDescriptor(name: "face")
            d.positions = MeshBuffer(h.corners.map { $0 + h.normal * lift })
            d.primitives = .triangles((0..<UInt32(h.corners.count)).map { $0 })
            guard let mesh = try? MeshResource.generate(from: [d]) else { continue }
            var material = UnlitMaterial(color: color)
            material.blending = .transparent(opacity: .init(floatLiteral: 0.6))
            highlightEntity.addChild(ModelEntity(mesh: mesh, materials: [material]))
        }
        if let loupe {
            loupe.highlight.removeAllChildren()
            for child in highlightEntity.children { loupe.highlight.addChild(child.clone(recursive: true)) }
        }
    }

    private func redrawPreview() {
        // Main view only: in the loupe the crosshair marks the point, and a marker there would cover it.
        drawPreview(into: previewEntity)
    }

    // MARK: Gestures

    @objc private func handleOrbit(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: arView)
        g.setTranslation(.zero, in: arView)
        orbit.orbit(dx: Float(t.x), dy: Float(t.y))
        applyCamera()
    }

    @objc private func handleMove(_ g: UIPanGestureRecognizer) {
        let t = g.translation(in: arView)
        g.setTranslation(.zero, in: arView)
        orbit.pan(dx: Float(t.x), dy: Float(t.y), viewHeight: Float(arView.bounds.height), verticalFOV: verticalFOV)
        applyCamera()
    }

    @objc private func handlePinch(_ g: UIPinchGestureRecognizer) {
        orbit.zoom(scale: Float(g.scale))
        g.scale = 1
        applyCamera()
    }

    @objc private func handleHold(_ g: UILongPressGestureRecognizer) {
        let p = g.location(in: arView)
        switch g.state {
        case .began:
            let cls = classifyHold?(p) ?? HoldClass(handle: nil, nearMeasurement: false)
            switch GestureRule.decide(elapsed: GestureRule.holdDelay, movement: 0,
                                      nearHandle: cls.handle != nil, nearMeasurement: cls.nearMeasurement) {
            case .loupePlace:
                beginPlacing(.new, at: p)
            default:
                // Near a measurement or handle: wait for movement (placing) or 0.5 s (delete prompt).
                holdState = .waiting(p, cls.handle)
                holdTask?.cancel()
                holdTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .seconds(GestureRule.deleteDelay - GestureRule.holdDelay))
                    guard !Task.isCancelled, let self, case .waiting(let start, _) = self.holdState else { return }
                    self.holdState = .finished
                    self.onLongPress?(start)
                }
            }
        case .changed:
            switch holdState {
            case .waiting(let start, let handle):
                let moved = hypot(p.x - start.x, p.y - start.y)
                let action = GestureRule.decide(elapsed: GestureRule.holdDelay, movement: moved,
                                                nearHandle: handle != nil, nearMeasurement: true)
                guard action == .handleDrag || action == .loupePlace else { return }
                holdTask?.cancel()
                beginPlacing(handle.map { .handle($0) } ?? .new, at: p)
            case .active:
                updatePlacing(at: p)
            default:
                break
            }
        case .ended:
            finishPlacing(at: p)
        default:
            cancelPlacing()
        }
    }

    /// Opens the loupe at a view-space point as a hold would. Used by tests.
    func beginPlacementPreview(at p: CGPoint) { beginPlacing(.new, at: p) }
    /// Moves the candidate point and loupe as a drag would. Used by tests.
    func movePlacementPreview(to p: CGPoint) { updatePlacing(at: p) }
    /// Closes the loupe without placing anything. Used by tests.
    func endPlacementPreview() { cancelPlacing() }

    private func beginPlacing(_ mode: PlaceMode, at p: CGPoint) {
        holdState = .active(mode)
        ensureLoupe()
        loupe?.isHidden = false
        updatePlacing(at: p)
    }

    private func updatePlacing(at p: CGPoint) {
        guard case .active(let mode) = holdState else { return }
        let hit = pickPoint(at: p)
        if let loupe {
            let planes = orbit.clipPlanes(radius: boundsRadius)
            loupe.update(frame: LoupeGeometry.frame(finger: p, bounds: arView.bounds), ray: arView.ray(through: p),
                         mainFOV: verticalFOV, viewHeight: arView.bounds.height, clipPlanes: planes,
                         hit: hit != nil, hitColor: resolved(markerColors.selected.uiColor))
        }
        switch mode {
        case .new:
            previewPoint = hit
            redrawPreview()
        case .handle(let ref):
            onAdjust?(.moved(ref, hit))
        }
    }

    private func finishPlacing(at p: CGPoint) {
        holdTask?.cancel()
        guard case .active(let mode) = holdState else {
            holdState = .idle
            return
        }
        let hit = pickPoint(at: p)
        endPlacing()
        switch mode {
        case .new:
            if let hit { onPick?(hit) }
        case .handle(let ref):
            onAdjust?(.ended(ref, hit))
        }
    }

    private func cancelPlacing() {
        holdTask?.cancel()
        if case .active(let mode) = holdState {
            endPlacing()
            if case .handle(let ref) = mode { onAdjust?(.cancelled(ref)) }
        }
        holdState = .idle
    }

    private func endPlacing() {
        holdState = .idle
        loupe?.isHidden = true
        if previewPoint != nil {
            previewPoint = nil
            redrawPreview()
        }
    }

    /// Nearest mesh point under a view-space point, world space (metres). Same path for taps and the loupe.
    func pickPoint(at point: CGPoint) -> SIMD3<Float>? {
        guard let root = modelRoot else { return nil }
        let hits = arView.hitTest(point, query: .all, mask: .all)
            .filter { isDescendant($0.entity, of: root) }
        return hits.min(by: { $0.distance < $1.distance })?.position
    }

    @objc private func handleTap(_ g: UITapGestureRecognizer) {
        guard let hit = pickPoint(at: g.location(in: arView)) else { return }
        onPick?(hit)
    }

    private func isDescendant(_ entity: Entity, of root: Entity) -> Bool {
        var e: Entity? = entity
        while let current = e {
            if current === root { return true }
            e = current.parent
        }
        return false
    }

    nonisolated func gestureRecognizer(_ a: UIGestureRecognizer,
                                       shouldRecognizeSimultaneouslyWith b: UIGestureRecognizer) -> Bool {
        !(a is UITapGestureRecognizer) && !(b is UITapGestureRecognizer)
            && !(a is UILongPressGestureRecognizer) && !(b is UILongPressGestureRecognizer)
    }
}

extension Entity {
    /// Removes every child. `children` is a live collection, so removing while iterating it directly skips
    /// entries; this iterates a copy.
    func removeAllChildren() {
        for child in Array(children) { child.removeFromParent() }
    }
}
