import XCTest
@testable import Snug

final class MeasureColorTests: XCTestCase {
    func testPresetListAndDefaults() {
        XCTAssertEqual(MeasureColor.allCases.map(\.displayName),
                       ["Cyan", "Blue", "Magenta", "Red", "Orange", "Yellow", "Green", "White", "Black"])
        XCTAssertEqual(MeasureColor.defaultRegular, .cyan)
        XCTAssertEqual(MeasureColor.defaultSelected, .magenta)
        XCTAssertEqual(Set(MeasureColor.allCases.map(\.hex)).count, MeasureColor.allCases.count)
    }

    func testHexComponents() {
        let w = MeasureColor.white.rgb
        XCTAssertEqual([w.r, w.g, w.b], [1, 1, 1])
        let k = MeasureColor.black.rgb
        XCTAssertEqual([k.r, k.g, k.b], [0, 0, 0])
        let b = MeasureColor.blue.rgb
        XCTAssertEqual(b.r, Double(0x25) / 255, accuracy: 1e-9)
        XCTAssertEqual(b.g, Double(0x63) / 255, accuracy: 1e-9)
        XCTAssertEqual(b.b, Double(0xEB) / 255, accuracy: 1e-9)
    }

    func testRawValueRoundTrip() {
        for c in MeasureColor.allCases { XCTAssertEqual(MeasureColor(rawValue: c.rawValue), c) }
        XCTAssertNil(MeasureColor(rawValue: "teal"))
    }

    func testContrastChoiceByLuminance() {
        XCTAssertEqual(MeasureColor.white.contrast, .black)
        XCTAssertEqual(MeasureColor.yellow.contrast, .black)
        XCTAssertEqual(MeasureColor.cyan.contrast, .black)
        XCTAssertEqual(MeasureColor.black.contrast, .white)
        XCTAssertEqual(MeasureColor.blue.contrast, .white)
        XCTAssertEqual(MeasureColor.black.luminance, 0, accuracy: 1e-9)
        XCTAssertEqual(MeasureColor.white.luminance, 1, accuracy: 1e-9)
        XCTAssertLessThan(MeasureColor.blue.luminance, MeasureColor.cyan.luminance)
    }

    func testEveryPresetContrastsWithItsPartner() {
        for c in MeasureColor.allCases {
            XCTAssertGreaterThanOrEqual(MeasureColor.contrastRatio(c, c.contrast), 4.5, "\(c)")
            XCTAssertTrue(c.contrast == .white || c.contrast == .black)
        }
    }

    func testPickingFreeColourChangesOnlyThatRole() {
        let r = MeasureColor.applying(.red, to: .regular, regular: .cyan, selected: .magenta)
        XCTAssertEqual(r.regular, .red)
        XCTAssertEqual(r.selected, .magenta)
        let s = MeasureColor.applying(.green, to: .selected, regular: .cyan, selected: .magenta)
        XCTAssertEqual(s.regular, .cyan)
        XCTAssertEqual(s.selected, .green)
    }

    func testPickingOthersColourResetsOtherToItsDefault() {
        // Regular takes magenta (selected's colour): selected falls back to its default, magenta, which is the
        // colour just chosen, so it moves to the next preset.
        let a = MeasureColor.applying(.magenta, to: .regular, regular: .cyan, selected: .magenta)
        XCTAssertEqual(a.regular, .magenta)
        XCTAssertEqual(a.selected, .red)
        // Regular takes orange while selected is orange: selected returns to magenta.
        let b = MeasureColor.applying(.orange, to: .regular, regular: .cyan, selected: .orange)
        XCTAssertEqual(b.regular, .orange)
        XCTAssertEqual(b.selected, .magenta)
        // Selected takes cyan while regular is cyan: regular's default is cyan, so it moves to the next, blue.
        let c = MeasureColor.applying(.cyan, to: .selected, regular: .cyan, selected: .magenta)
        XCTAssertEqual(c.selected, .cyan)
        XCTAssertEqual(c.regular, .blue)
        // Selected takes red while regular is red: regular returns to cyan.
        let d = MeasureColor.applying(.red, to: .selected, regular: .red, selected: .magenta)
        XCTAssertEqual(d.selected, .red)
        XCTAssertEqual(d.regular, .cyan)
    }

    func testRolesNeverShareAPreset() {
        for role in [MeasureColor.Role.regular, .selected] {
            for r in MeasureColor.allCases {
                for s in MeasureColor.allCases where r != s {
                    for choice in MeasureColor.allCases {
                        let out = MeasureColor.applying(choice, to: role, regular: r, selected: s)
                        XCTAssertNotEqual(out.regular, out.selected)
                        XCTAssertEqual(role == .regular ? out.regular : out.selected, choice)
                    }
                }
            }
        }
    }
}

final class DashLayoutTests: XCTestCase {
    func testAlternatesStartingWithPrimaryAndCoversTheLength() {
        for length: Float in [0.012, 0.05, 0.123, 0.4] {
            let d = DashLayout.dashes(length: length, dash: 0.01)
            XCTAssertEqual(d.first?.start, 0)
            XCTAssertEqual(d.last?.end ?? 0, length, accuracy: 1e-6)
            XCTAssertEqual(d.reduce(0) { $0 + ($1.end - $1.start) }, length, accuracy: 1e-5)
            for (i, x) in d.enumerated() {
                XCTAssertEqual(x.primary, i % 2 == 0)
                if i > 0 { XCTAssertEqual(x.start, d[i - 1].end, accuracy: 1e-6) }
            }
        }
    }

    func testCounts() {
        XCTAssertEqual(DashLayout.dashes(length: 0.05, dash: 0.01).count, 5)
        XCTAssertEqual(DashLayout.dashes(length: 0.123, dash: 0.01).count, 12)
        XCTAssertEqual(DashLayout.dashes(length: 0.4, dash: 0.01).count, 40)
    }

    func testVeryShortLineShowsBothColours() {
        let d = DashLayout.dashes(length: 0.001, dash: 0.01)
        XCTAssertEqual(d.count, 2)
        XCTAssertEqual(d.filter(\.primary).count, 1)
        XCTAssertEqual(d.filter { !$0.primary }.count, 1)
        XCTAssertEqual(d.reduce(0) { $0 + ($1.end - $1.start) }, 0.001, accuracy: 1e-8)
    }

    func testDegenerateInputGivesNoDashes() {
        XCTAssertTrue(DashLayout.dashes(length: 0, dash: 0.01).isEmpty)
        XCTAssertTrue(DashLayout.dashes(length: 0.1, dash: 0).isEmpty)
    }
}

final class MeasureHitTests: XCTestCase {
    private let a = UUID(), b = UUID()

    func testDistanceToSegment() {
        XCTAssertEqual(MeasureHit.distance(from: CGPoint(x: 50, y: 10), toSegment: CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0)), 10, accuracy: 1e-9)
        // Beyond the end: distance to the end point.
        XCTAssertEqual(MeasureHit.distance(from: CGPoint(x: 130, y: 40), toSegment: CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0)), 50, accuracy: 1e-9)
        // Zero length: distance to the point.
        XCTAssertEqual(MeasureHit.distance(from: CGPoint(x: 3, y: 4), toSegment: CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 0)), 5, accuracy: 1e-9)
    }

    func testHitWithinRadius() {
        let c = [MeasureHit.Candidate(id: a, a: CGPoint(x: 0, y: 0), b: CGPoint(x: 100, y: 0))]
        XCTAssertEqual(MeasureHit.target(at: CGPoint(x: 50, y: 20), candidates: c, pending: nil), .measurement(a))
        XCTAssertEqual(MeasureHit.target(at: CGPoint(x: 50, y: 24), candidates: c, pending: nil), .measurement(a))
    }

    func testMissOutsideRadius() {
        let c = [MeasureHit.Candidate(id: a, a: CGPoint(x: 0, y: 0), b: CGPoint(x: 100, y: 0))]
        XCTAssertNil(MeasureHit.target(at: CGPoint(x: 50, y: 25), candidates: c, pending: nil))
        XCTAssertNil(MeasureHit.target(at: CGPoint(x: 125, y: 0), candidates: c, pending: nil))
        XCTAssertNil(MeasureHit.target(at: CGPoint(x: 0, y: 0), candidates: [], pending: nil))
    }

    func testNearestOfTwo() {
        let c = [MeasureHit.Candidate(id: a, a: CGPoint(x: 0, y: 0), b: CGPoint(x: 100, y: 0)),
                 MeasureHit.Candidate(id: b, a: CGPoint(x: 0, y: 30), b: CGPoint(x: 100, y: 30))]
        XCTAssertEqual(MeasureHit.target(at: CGPoint(x: 50, y: 12), candidates: c, pending: nil), .measurement(a))
        XCTAssertEqual(MeasureHit.target(at: CGPoint(x: 50, y: 18), candidates: c, pending: nil), .measurement(b))
    }

    func testDegenerateMeasurementActsAsPoint() {
        let c = [MeasureHit.Candidate(id: a, a: CGPoint(x: 10, y: 10), b: CGPoint(x: 10, y: 10))]
        XCTAssertEqual(MeasureHit.target(at: CGPoint(x: 20, y: 20), candidates: c, pending: nil), .measurement(a))
        XCTAssertNil(MeasureHit.target(at: CGPoint(x: 50, y: 50), candidates: c, pending: nil))
    }

    func testUnprojectableMeasurementIsSkipped() {
        let c = [MeasureHit.Candidate(id: a, a: nil, b: CGPoint(x: 10, y: 10)),
                 MeasureHit.Candidate(id: b, a: CGPoint(x: 0, y: 0), b: nil)]
        XCTAssertNil(MeasureHit.target(at: CGPoint(x: 10, y: 10), candidates: c, pending: nil))
    }

    func testPendingPointCompetesWithMeasurements() {
        let c = [MeasureHit.Candidate(id: a, a: CGPoint(x: 0, y: 0), b: CGPoint(x: 100, y: 0))]
        XCTAssertEqual(MeasureHit.target(at: CGPoint(x: 50, y: 40), candidates: c, pending: CGPoint(x: 50, y: 50)), .pending)
        XCTAssertEqual(MeasureHit.target(at: CGPoint(x: 50, y: 5), candidates: c, pending: CGPoint(x: 50, y: 20)), .measurement(a))
        XCTAssertNil(MeasureHit.target(at: CGPoint(x: 300, y: 300), candidates: c, pending: CGPoint(x: 50, y: 50)))
    }
}

final class HandleHitTests: XCTestCase {
    private let id = UUID()
    private func selected(_ a: CGPoint?, _ b: CGPoint?) -> MeasureHit.Selected { .init(id: id, a: a, b: b) }

    func testHitsEitherEnd() {
        let sel = selected(CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0))
        XCTAssertEqual(MeasureHit.handle(at: CGPoint(x: 10, y: 10), selected: sel, pending: nil), .measurement(id, .a))
        XCTAssertEqual(MeasureHit.handle(at: CGPoint(x: 95, y: -5), selected: sel, pending: nil), .measurement(id, .b))
    }

    func testNearestOfTwoWhenBothInRange() {
        let sel = selected(CGPoint(x: 0, y: 0), CGPoint(x: 30, y: 0))
        XCTAssertEqual(MeasureHit.handle(at: CGPoint(x: 10, y: 0), selected: sel, pending: nil), .measurement(id, .a))
        XCTAssertEqual(MeasureHit.handle(at: CGPoint(x: 20, y: 0), selected: sel, pending: nil), .measurement(id, .b))
    }

    func testMissAndEdgeOfRadius() {
        let sel = selected(CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 0))
        XCTAssertNil(MeasureHit.handle(at: CGPoint(x: 50, y: 0), selected: sel, pending: nil))
        XCTAssertNil(MeasureHit.handle(at: CGPoint(x: 0, y: 25), selected: sel, pending: nil))
        XCTAssertEqual(MeasureHit.handle(at: CGPoint(x: 0, y: 24), selected: sel, pending: nil), .measurement(id, .a))
    }

    func testNoSelectionMeansNoHandle() {
        XCTAssertNil(MeasureHit.handle(at: CGPoint(x: 0, y: 0), selected: nil, pending: nil))
    }

    func testUnprojectableEndIsSkipped() {
        let sel = selected(nil, CGPoint(x: 100, y: 0))
        XCTAssertNil(MeasureHit.handle(at: CGPoint(x: 0, y: 0), selected: sel, pending: nil))
        XCTAssertEqual(MeasureHit.handle(at: CGPoint(x: 100, y: 0), selected: sel, pending: nil), .measurement(id, .b))
    }

    func testPendingPointHasAHandleWithoutSelection() {
        XCTAssertEqual(MeasureHit.handle(at: CGPoint(x: 5, y: 5), selected: nil, pending: CGPoint(x: 0, y: 0)), .pending)
        XCTAssertNil(MeasureHit.handle(at: CGPoint(x: 50, y: 50), selected: nil, pending: CGPoint(x: 0, y: 0)))
    }

    func testPendingAndSelectedCompete() {
        let sel = selected(CGPoint(x: 0, y: 0), CGPoint(x: 200, y: 0))
        XCTAssertEqual(MeasureHit.handle(at: CGPoint(x: 18, y: 0), selected: sel, pending: CGPoint(x: 10, y: 0)), .pending)
        XCTAssertEqual(MeasureHit.handle(at: CGPoint(x: 3, y: 0), selected: sel, pending: CGPoint(x: 10, y: 0)), .measurement(id, .a))
    }
}

final class LoupeGeometryTests: XCTestCase {
    private let bounds = CGRect(x: 0, y: 0, width: 400, height: 600)
    private var d: CGFloat { LoupeGeometry.diameter }

    private func assertInside(_ r: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(bounds.contains(r), "\(r)", file: file, line: line)
        XCTAssertEqual(r.width, d, file: file, line: line)
        XCTAssertEqual(r.height, d, file: file, line: line)
    }

    func testAboveAndCentredInTheMiddle() {
        let f = CGPoint(x: 200, y: 400)
        let r = LoupeGeometry.frame(finger: f, bounds: bounds)
        assertInside(r)
        XCTAssertEqual(r.midX, 200)
        XCTAssertLessThanOrEqual(r.maxY, f.y - LoupeGeometry.gap + 0.001)
    }

    func testFlipsBelowNearTheTop() {
        let f = CGPoint(x: 200, y: 60)
        let r = LoupeGeometry.frame(finger: f, bounds: bounds)
        assertInside(r)
        XCTAssertGreaterThanOrEqual(r.minY, f.y + LoupeGeometry.gap - 0.001)
    }

    func testShiftsSidewaysNearTheEdges() {
        let left = LoupeGeometry.frame(finger: CGPoint(x: 5, y: 400), bounds: bounds)
        assertInside(left)
        XCTAssertEqual(left.minX, LoupeGeometry.margin)
        let right = LoupeGeometry.frame(finger: CGPoint(x: 398, y: 400), bounds: bounds)
        assertInside(right)
        XCTAssertEqual(right.maxX, 400 - LoupeGeometry.margin)
    }

    func testCornersStayInside() {
        for f in [CGPoint(x: 0, y: 0), CGPoint(x: 400, y: 0), CGPoint(x: 0, y: 600), CGPoint(x: 400, y: 600)] {
            assertInside(LoupeGeometry.frame(finger: f, bounds: bounds))
        }
    }

    func testFingerNeverCoveredWhenRoomExists() {
        for f in [CGPoint(x: 200, y: 300), CGPoint(x: 20, y: 100), CGPoint(x: 380, y: 590), CGPoint(x: 200, y: 50)] {
            XCTAssertFalse(LoupeGeometry.frame(finger: f, bounds: bounds).contains(f), "\(f)")
        }
    }
}

final class GestureRuleTests: XCTestCase {
    private func decide(_ t: TimeInterval, _ move: CGFloat, handle: Bool = false, near: Bool = false) -> GestureRule.Action {
        GestureRule.decide(elapsed: t, movement: move, nearHandle: handle, nearMeasurement: near)
    }

    func testBeforeTheHoldDelay() {
        XCTAssertEqual(decide(0.05, 0), .undecided)          // a tap picks on release
        XCTAssertEqual(decide(0.05, 4), .undecided)
        XCTAssertEqual(decide(0.05, 30), .orbit)             // a quick drag orbits
        XCTAssertEqual(decide(0.10, 30, near: true), .orbit)
        XCTAssertEqual(decide(0.14, 30, handle: true, near: true), .orbit)
    }

    func testHoldAwayFromMeasurementsOpensLoupe() {
        XCTAssertEqual(decide(0.15, 0), .loupePlace)
        XCTAssertEqual(decide(0.30, 2), .loupePlace)
        XCTAssertEqual(decide(0.80, 0), .loupePlace)
        XCTAssertEqual(decide(0.30, 50), .loupePlace)
    }

    func testHoldNearMeasurementWaitsThenPromptsOrPlaces() {
        XCTAssertEqual(decide(0.15, 0, near: true), .undecided)
        XCTAssertEqual(decide(0.40, 5, near: true), .undecided)
        XCTAssertEqual(decide(0.50, 5, near: true), .deletePrompt)
        XCTAssertEqual(decide(1.20, 0, near: true), .deletePrompt)
        XCTAssertEqual(decide(0.30, 15, near: true), .loupePlace)
    }

    func testHoldOnHandleDragsWhenMovedAndPromptsWhenStill() {
        XCTAssertEqual(decide(0.15, 0, handle: true, near: true), .undecided)
        XCTAssertEqual(decide(0.30, 20, handle: true, near: true), .handleDrag)
        XCTAssertEqual(decide(0.60, 0, handle: true, near: true), .deletePrompt)
        XCTAssertEqual(decide(0.30, 20, handle: true), .handleDrag)
    }

    func testMovementThresholdIsExclusive() {
        XCTAssertEqual(decide(0.3, GestureRule.slop, near: true), .undecided)
        XCTAssertEqual(decide(0.3, GestureRule.slop + 0.1, near: true), .loupePlace)
        XCTAssertEqual(decide(0.1, GestureRule.slop), .undecided)
        XCTAssertEqual(decide(0.1, GestureRule.slop + 0.1), .orbit)
    }
}

final class MeasureAdjustTests: XCTestCase {
    func testPointMeasurementIsAdjustable() {
        XCTAssertTrue(MeasureAdjust.isAdjustable(SnugMeasurement(label: "M1", pointA: [0, 0, 0], pointB: [1, 0, 0])))
    }

    func testReplacingAnEndPointKeepsIdAndLabelAndRecomputesDistance() {
        let m = SnugMeasurement(label: "M1", pointA: [0, 0, 0], pointB: [0.1, 0, 0])
        let moved = SnugMeasurement(id: m.id, label: m.label, pointA: m.pointA, pointB: [0.2, 0, 0])
        XCTAssertEqual(moved.id, m.id)
        XCTAssertEqual(moved.label, "M1")
        XCTAssertEqual(moved.distanceMM, 200, accuracy: 1e-3)
    }
}
