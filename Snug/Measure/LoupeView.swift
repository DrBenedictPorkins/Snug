import RealityKit
import UIKit
import simd

/// Circular magnifier shown above the finger while a point is being placed.
///
/// Rendering: a second, small non-AR `ARView` with its own scene holding clones of the model, the box and
/// the markers (a clone shares mesh and material resources, so it is cheap). Its camera sits at the main
/// camera's position, looks along the ray through the finger and has a narrower field of view, so the
/// centre of the loupe is exactly the pixel under the finger, magnified `zoom` times. Because it is a live
/// render view it draws at display rate with no per-frame readback; a snapshot-per-frame approach
/// (`ARView.snapshot`) is asynchronous and far too slow for this.
@MainActor
final class LoupeView: UIView {
    static let zoom: CGFloat = 3.5

    let renderView = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
    let anchor = AnchorEntity(world: .zero)
    let overlay = Entity()
    let preview = Entity()
    let highlight = Entity()
    let box = Entity()
    private let camera = PerspectiveCamera()
    private let clip = UIView()
    private let underlay = CAShapeLayer()
    private let cross = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        let d = LoupeGeometry.diameter
        self.frame = CGRect(x: 0, y: 0, width: d, height: d)
        isUserInteractionEnabled = false
        isHidden = true
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.28
        layer.shadowRadius = 8
        layer.shadowOffset = CGSize(width: 0, height: 3)

        clip.frame = bounds
        clip.layer.cornerRadius = d / 2
        clip.layer.masksToBounds = true
        clip.layer.borderWidth = 1
        clip.isUserInteractionEnabled = false
        addSubview(clip)

        renderView.frame = bounds
        renderView.isUserInteractionEnabled = false
        renderView.environment.lighting.intensityExponent = 1
        clip.addSubview(renderView)

        let light = DirectionalLight()
        light.light.intensity = 3000
        camera.addChild(light)
        anchor.addChild(camera)
        anchor.addChild(overlay)
        anchor.addChild(preview)
        anchor.addChild(highlight)
        anchor.addChild(box)
        renderView.scene.addAnchor(anchor)

        // Crosshair with a gap at the centre so the target stays visible. Two strokes: a wider contrast
        // one underneath, the colour on top.
        let c = CGPoint(x: d / 2, y: d / 2)
        let path = UIBezierPath()
        for (dx, dy) in [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0)] {
            path.move(to: CGPoint(x: c.x + dx * 5, y: c.y + dy * 5))
            path.addLine(to: CGPoint(x: c.x + dx * 20, y: c.y + dy * 20))
        }
        for (layer, width) in [(underlay, CGFloat(4)), (cross, CGFloat(2))] {
            layer.path = path.cgPath
            layer.fillColor = nil
            layer.lineWidth = width
            layer.lineCap = .round
            self.layer.addSublayer(layer)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Adds the model clone once the viewer has loaded.
    func install(model: Entity) {
        anchor.addChild(model)
    }

    /// Positions the loupe and aims its camera. `ray` is the main view's ray through the finger.
    func update(frame: CGRect, ray: (origin: SIMD3<Float>, direction: SIMD3<Float>)?, mainFOV: Float,
                viewHeight: CGFloat, clipPlanes: (near: Float, far: Float), hit: Bool, hitColor: UIColor) {
        self.frame = frame
        if let ray, viewHeight > 0 {
            let fov = 2 * atan(tan(mainFOV / 2) * Float(LoupeGeometry.diameter / Self.zoom / viewHeight))
            camera.camera = PerspectiveCameraComponent(near: clipPlanes.near, far: clipPlanes.far,
                                                       fieldOfViewInDegrees: fov * 180 / .pi)
            camera.look(at: ray.origin + ray.direction, from: ray.origin, relativeTo: nil)
        }
        clip.layer.borderColor = UIColor(Theme.Colors.separator).resolvedColor(with: traitCollection).cgColor
        let stroke = hit ? hitColor : UIColor(Theme.Colors.textSecondary).resolvedColor(with: traitCollection)
        cross.strokeColor = stroke.cgColor
        underlay.strokeColor = (hit ? MeasureColor.contrastUIColor(for: hitColor) : Theme.UIColors.background
            .resolvedColor(with: traitCollection)).cgColor
    }
}
