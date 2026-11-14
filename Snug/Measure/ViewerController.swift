import RealityKit
import UIKit
import simd

/// ARView subclass that reports layout so the model can be framed once the size is known.
final class ViewerARView: ARView {
    var onLayout: (() -> Void)?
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

    private let anchor = AnchorEntity(world: .zero)
    private let cameraEntity = PerspectiveCamera()
    private let overlay = Entity()
    private var modelRoot: Entity?
    private var orbit = OrbitCamera()
    private var boundsRadius: Float = 1
    private var boundsCenter: SIMD3<Float> = .zero
    private var needsFraming = false
    private let verticalFOV: Float = 45 * .pi / 180

    override init() {
        super.init()
        arView.cameraMode = .nonAR
        arView.automaticallyConfigureSession = false
        arView.environment.background = .color(UIColor(white: 0.16, alpha: 1))
        arView.environment.lighting.intensityExponent = 1

        cameraEntity.camera = PerspectiveCameraComponent(
            near: 0.001, far: 100, fieldOfViewInDegrees: 45)
        let light = DirectionalLight()
        light.light.intensity = 3000
        cameraEntity.addChild(light)
        anchor.addChild(cameraEntity)
        arView.scene.addAnchor(anchor)

        arView.onLayout = { [weak self] in self?.frameIfNeeded() }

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
    }

    // MARK: Markers

    /// Redraws markers. Points are world space (metres); the overlay is a child of the anchor.
    func showMarkers(measurements: [SnugMeasurement], pending: SIMD3<Float>?, selected: UUID?) {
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
            let color: UIColor = isSelected ? .systemOrange : .systemCyan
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
        if let pending { sphere(at: pending, color: .systemYellow) }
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
