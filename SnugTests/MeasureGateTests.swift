import XCTest
import UIKit
@testable import Snug

/// Measuring is possible, and markers are drawn, only while the Measurements tab is selected.
/// The viewer screen also turns off the navigation back swipe.
@MainActor
final class MeasureGateTests: XCTestCase {
    func testPickIsIgnoredWhileMeasuringIsOff() {
        let session = MeasureSession()
        session.measuringActive = false
        session.pick([0, 0, 0])
        XCTAssertNil(session.pending)
        XCTAssertTrue(session.measurements.isEmpty)
    }

    func testLeavingMeasuringClearsTheFirstPoint() {
        let session = MeasureSession()
        session.pick([0, 0, 0])
        XCTAssertNotNil(session.pending)
        session.measuringActive = false
        XCTAssertNil(session.pending)
        session.measuringActive = true
        XCTAssertNil(session.pending)
    }

    func testMeasuringOffDisablesTapAndHoldOnTheViewer() {
        let session = MeasureSession()
        let viewer = session.viewer
        XCTAssertTrue(viewer.isMeasuringEnabled)
        session.measuringActive = false
        XCTAssertFalse(viewer.isMeasuringEnabled)
        session.measuringActive = true
        XCTAssertTrue(viewer.isMeasuringEnabled)
    }

    func testBackSwipeIsDisabledAndRestored() {
        let root = UIViewController()
        let nav = UINavigationController(rootViewController: root)
        let controller = BackSwipeDisabler.Controller()
        root.addChild(controller)
        root.view.addSubview(controller.view)
        controller.didMove(toParent: root)

        let edge = nav.interactivePopGestureRecognizer
        XCTAssertNotNil(edge)
        let edgeBefore = edge?.isEnabled
        var content: UIGestureRecognizer?
        if #available(iOS 26.0, *) { content = nav.interactiveContentPopGestureRecognizer }
        let contentBefore = content?.isEnabled

        controller.disable()
        XCTAssertEqual(edge?.isEnabled, false)
        if let content { XCTAssertFalse(content.isEnabled) }

        controller.restore()
        XCTAssertEqual(edge?.isEnabled, edgeBefore)
        XCTAssertEqual(content?.isEnabled, contentBefore)
    }
}
