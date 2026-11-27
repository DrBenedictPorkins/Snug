import RealityKit
import UIKit
import simd

/// ARView subclass that reports layout so the model can be framed once the size is known.
final class ViewerARView: ARView {
    var onLayout: (() -> Void)?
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
    private let boxEntity = Entity()
    private var modelRoot: Entity?
    private var orbit = OrbitCamera()
    private var boundsRadius: Float = 1
    private var boundsCenter: SIMD3<Float> = .zero
    private var needsFraming = false
    private let verticalFOV: Float = 45 * .pi / 180
    private var lastMarkers: (measurements: [SnugMeasurement], pending: SIMD3<Float>?, selected: UUID?)?

    override init() {
        super.init()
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
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        for g in [orbitPan, movePan, pinch, tap] as [UIGestureRecognizer] {
            g.delegate = self
            arView.addGestureRecognizer(g)
        }
    }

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
        worldBounds = (bounds.min, bounds.max)
        buildBox(min: bounds.min, max: bounds.max)
        anchor.addChild(boxEntity)
        modelRoot = root
        needsFraming = true
        frameIfNeeded()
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
        for child in boxEntity.children {
            (child as? ModelEntity)?.model?.materials = [material]
        }
        if let m = lastMarkers { showMarkers(measurements: m.measurements, pending: m.pending, selected: m.selected) }
    }

    // MARK: Bounding box

    /// Thin wireframe at the model's world bounds (metres). Children of the anchor, never of the model root.
    private func buildBox(min lo: SIMD3<Float>, max hi: SIMD3<Float>) {
        for child in boxEntity.children { child.removeFromParent() }
        let radius = boundsRadius * 0.003
        for (a, b) in BoxGeometry.edges(min: lo, max: hi) {
            let seg = ModelSpace.segment(from: a, to: b)
            guard seg.length > 0 else { continue }
            let e = ModelEntity(mesh: .generateCylinder(height: seg.length, radius: radius),
                                materials: [UnlitMaterial(color: boxColor)])
            e.position = seg.center
            e.orientation = seg.rotation
            boxEntity.addChild(e)
        }
    }

    func setBoxVisible(_ visible: Bool) { boxEntity.isEnabled = visible }

    /// View-space projection of world points (metres). nil for a point that cannot be projected.
    func project(_ points: [SIMD3<Float>]) -> [CGPoint?] {
        points.map { arView.project($0) }
    }

    // MARK: Markers

    /// Redraws markers. Points are world space (metres); the overlay is a child of the anchor.
    func showMarkers(measurements: [SnugMeasurement], pending: SIMD3<Float>?, selected: UUID?) {
        lastMarkers = (measurements, pending, selected)
        for child in overlay.children { child.removeFromParent() }
        let sphereR = boundsRadius * 0.012
        let lineR = boundsRadius * 0.004

        func sphere(at p: SIMD3<Float>, color: UIColor) {
            let e = ModelEntity(mesh: .generateSphere(radius: sphereR),
                                materials: [UnlitMaterial(color: color)])
            e.position = p
            overlay.addChild(e)
        }

        for m in measurements {
            let isSelected = m.id == selected
            let color = resolved(isSelected ? Theme.UIColors.accent : Theme.UIColors.textPrimary)
            sphere(at: m.pointA, color: color)
            sphere(at: m.pointB, color: color)
            let seg = ModelSpace.segment(from: m.pointA, to: m.pointB)
            guard seg.length > 0 else { continue }
            let line = ModelEntity(mesh: .generateCylinder(height: seg.length, radius: isSelected ? lineR * 1.5 : lineR),
                                   materials: [UnlitMaterial(color: color)])
            line.position = seg.center
            line.orientation = seg.rotation
            overlay.addChild(line)
        }
        if let pending { sphere(at: pending, color: resolved(UIColor(Theme.Colors.check))) }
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

    @objc private func handleTap(_ g: UITapGestureRecognizer) {
        guard let root = modelRoot else { return }
        let point = g.location(in: arView)
        let hits = arView.hitTest(point, query: .all, mask: .all)
            .filter { isDescendant($0.entity, of: root) }
        guard let hit = hits.min(by: { $0.distance < $1.distance }) else { return }
        onPick?(hit.position)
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
    }
}
