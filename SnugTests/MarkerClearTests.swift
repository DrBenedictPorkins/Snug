import XCTest
import RealityKit
@testable import Snug

/// Deleting a measurement must remove all of its markers: line dashes and both end points.
@MainActor
final class MarkerClearTests: XCTestCase {
    /// RealityKit's child collection is live: removing children while iterating it skips some.
    func testRemovingWhileIteratingChildrenSkipsSome() {
        let parent = Entity()
        for _ in 0..<10 { parent.addChild(Entity()) }
        for child in parent.children { child.removeFromParent() }
        XCTAssertGreaterThan(parent.children.count, 0, "if this fails, the live-collection premise is wrong")
    }

    func testRemoveAllChildrenLeavesNone() {
        let parent = Entity()
        for _ in 0..<10 { parent.addChild(Entity()) }
        parent.removeAllChildren()
        XCTAssertEqual(parent.children.count, 0)
    }

    /// The reported bug: deleting the only measurement left its line and one end point drawn.
    func testClearingMarkersRemovesEveryEntity() {
        let viewer = MeasureSession().viewer
        let m = SnugMeasurement(label: "A", pointA: [0, 0, 0], pointB: [0.2, 0, 0])
        viewer.showMarkers(measurements: [m], pending: [0, 0.1, 0], selected: m.id)
        XCTAssertGreaterThan(viewer.markerEntityCount, 0)
        viewer.showMarkers(measurements: [], pending: nil, selected: nil)
        XCTAssertEqual(viewer.markerEntityCount, 0)
    }
}
