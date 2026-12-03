import XCTest
import RealityKit
import simd
@testable import Snug

final class MeasureTests: XCTestCase {
    func testMMFormatting() {
        XCTAssertEqual(MeasureFormat.mm(12.34), "12.3 mm")
        XCTAssertEqual(MeasureFormat.mm(0.06), "0.1 mm")
        XCTAssertEqual(MeasureFormat.mm(100), "100.0 mm")
    }

    func testDistanceMM() {
        let m = SnugMeasurement(label: "M1", pointA: [0, 0, 0], pointB: [0.03, 0.04, 0])
        XCTAssertEqual(m.distanceMM, 50, accuracy: 1e-4)
    }

    func testLabelNumbering() {
        XCTAssertEqual(MeasureLabels.nextLabel(existing: []), "M1")
        XCTAssertEqual(MeasureLabels.nextLabel(existing: ["M1", "M2"]), "M3")
        XCTAssertEqual(MeasureLabels.nextLabel(existing: ["M1", "M3", "width"]), "M4")
        XCTAssertEqual(MeasureLabels.nextLabel(existing: ["Mx", "slot"]), "M1")
    }

    func testFaceLabelsCountSeparately() {
        XCTAssertEqual(MeasureLabels.nextLabel(existing: [], mode: .faces), "F1")
        XCTAssertEqual(MeasureLabels.nextLabel(existing: ["M1", "M2"], mode: .faces), "F1")
        XCTAssertEqual(MeasureLabels.nextLabel(existing: ["M1", "F1", "F4"], mode: .faces), "F5")
        XCTAssertEqual(MeasureLabels.nextLabel(existing: ["M1", "F1", "F4"]), "M2")
    }

    func testListShowsOneKindPerMode() {
        let point = SnugMeasurement(label: "M1", pointA: [0, 0, 0], pointB: [0.03, 0.04, 0])
        var face = SnugMeasurement(label: "M2", pointA: [0, 0, 0], pointB: [0, 0.01, 0])
        face.kind = .faces
        XCTAssertEqual(MeasureList.visible([point, face], mode: .points).map(\.id), [point.id])
        XCTAssertEqual(MeasureList.visible([point, face], mode: .faces).map(\.id), [face.id])
        XCTAssertTrue(MeasureList.visible([point], mode: .faces).isEmpty)
        XCTAssertEqual(MeasureList.emptyText(mode: .faces), "No face measurements")
        XCTAssertEqual(MeasureList.emptyText(mode: .points), "No point measurements")
    }

    func testSegmentSpansEndpoints() {
        let a = SIMD3<Float>(0.1, 0.2, 0.3), b = SIMD3<Float>(-0.1, 0.5, 0.0)
        let s = ModelSpace.segment(from: a, to: b)
        XCTAssertEqual(Double(s.length), SnugMeasurement.distanceMM(a, b) / 1000, accuracy: 1e-6)
        let top = s.center + s.rotation.act([0, 1, 0]) * (s.length / 2)
        XCTAssertEqual(simd_distance(top, b), 0, accuracy: 1e-6)
        let down = ModelSpace.segment(from: [0, 1, 0], to: [0, 0, 0])
        XCTAssertEqual(simd_distance(down.rotation.act([0, 1, 0]), [0, -1, 0]), 0, accuracy: 1e-6)
    }

    func testOrbitClampAndZoom() {
        var c = OrbitCamera()
        c.frame(center: .zero, radius: 0.1, verticalFOV: 0.8, aspect: 0.5)
        c.orbit(dx: 0, dy: 100000)
        XCTAssertLessThanOrEqual(c.pitch, OrbitCamera.maxPitch)
        let d = c.distance
        c.zoom(scale: 2)
        XCTAssertEqual(c.distance, d / 2, accuracy: 1e-6)
        c.zoom(scale: 1e9)
        XCTAssertEqual(c.distance, c.minDistance, accuracy: 1e-9)
    }

    func testPanMovesTargetInCameraPlane() {
        var c = OrbitCamera()
        c.distance = 1
        let before = c.target
        c.pan(dx: 100, dy: 0, viewHeight: 800, verticalFOV: .pi / 2)
        let delta = c.target - before
        XCTAssertEqual(simd_dot(delta, c.basis.up), 0, accuracy: 1e-6)
        XCTAssertLessThan(simd_dot(delta, c.basis.right), 0)
    }

    func testMeasurementsRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appending(path: "measurements.json")
        XCTAssertEqual(try MeasurementFile.load(from: url), [])
        let items = [
            SnugMeasurement(label: "M1", pointA: [0.001, 0.002, 0.003], pointB: [0.051, 0.002, 0.003]),
            SnugMeasurement(label: "slot", pointA: [0, 0, 0], pointB: [0, 0.0123, 0]),
        ]
        try MeasurementFile.save(items, to: url)
        XCTAssertEqual(try MeasurementFile.load(from: url), items)
    }

    /// Static-mesh collision hits the true triangle surface under a transformed parent.
    @MainActor
    func testStaticMeshRaycastHitsSurface() async throws {
        let view = ARView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        let anchor = AnchorEntity(world: .zero)
        let root = Entity()
        root.position = [1, 0, 0]
        let box = ModelEntity(mesh: .generateBox(size: 0.1))
        let shape = try await ShapeResource.generateStaticMesh(from: box.model!.mesh)
        box.components.set(CollisionComponent(shapes: [shape]))
        root.addChild(box)
        anchor.addChild(root)
        view.scene.addAnchor(anchor)

        let hits = view.scene.raycast(from: [1, 0, 1], to: [1, 0, -1], query: .all)
        let hit = try XCTUnwrap(hits.min { $0.distance < $1.distance })
        XCTAssertEqual(hit.position.z, 0.05, accuracy: 1e-4)
        XCTAssertEqual(hit.position.x, 1, accuracy: 1e-4)
    }

    /// A 10-unit cube in a file with metersPerUnit = 0.01 is 100 mm. Loads it
    /// through ViewerController (the app's code path) and raycasts opposite faces.
    @MainActor
    func testViewerMeasuresInMetresWhenFileIsCentimetres() async throws {
        let url = try UnitFixture.cube(metersPerUnit: 0.01, size: 10)
        let controller = ViewerController()
        try await controller.load(url: url)
        let scene = controller.arView.scene
        // Cube spans 0..0.1 m on every axis in world space.
        let front = try XCTUnwrap(scene.raycast(from: [0.05, 0.05, 1], to: [0.05, 0.05, -1], query: .nearest).first)
        let back = try XCTUnwrap(scene.raycast(from: [0.05, 0.05, -1], to: [0.05, 0.05, 1], query: .nearest).first)
        let m = SnugMeasurement(label: "z", pointA: front.position, pointB: back.position)
        XCTAssertEqual(m.distanceMM, 100, accuracy: 0.05)
    }
}

/// Writes a cube as .usda with the given metersPerUnit.
enum UnitFixture {
    static func cube(metersPerUnit: Double, size: Double) throws -> URL {
        let s = size
        let text = """
        #usda 1.0
        (
            defaultPrim = "Root"
            metersPerUnit = \(metersPerUnit)
            upAxis = "Y"
        )
        def Xform "Root"
        {
            def Mesh "Cube"
            {
                int[] faceVertexCounts = [4, 4, 4, 4, 4, 4]
                int[] faceVertexIndices = [0,1,3,2, 2,3,7,6, 6,7,5,4, 4,5,1,0, 2,6,4,0, 7,3,1,5]
                point3f[] points = [(0,0,0),(0,0,\(s)),(0,\(s),0),(0,\(s),\(s)),(\(s),0,0),(\(s),0,\(s)),(\(s),\(s),0),(\(s),\(s),\(s))]
            }
        }
        """
        let url = FileManager.default.temporaryDirectory
            .appending(path: "cube_\(UUID().uuidString).usda")
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }
}
