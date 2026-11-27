import XCTest
import simd
@testable import Snug

final class FacesFlowTests: XCTestCase {
    func testFullFlowToCreation() {
        var f = FacesFlow()
        XCTAssertEqual(f.statusText, "Tap a flat face.")
        XCTAssertEqual(f.apply(.face), .storeFirst)
        XCTAssertEqual(f.statusText, "Tap the opposite face.")
        XCTAssertTrue(f.hasFirst)
        XCTAssertEqual(f.apply(.face), .createMeasurement)
        XCTAssertFalse(f.hasFirst)
        XCTAssertEqual(f.statusText, "Tap a flat face.")
    }

    func testNotOnTheSurfaceChangesNothing() {
        var f = FacesFlow()
        XCTAssertEqual(f.apply(.noSurface), .none)
        XCTAssertEqual(f, FacesFlow())
        _ = f.apply(.face)
        let before = f
        XCTAssertEqual(f.apply(.noSurface), .none)
        XCTAssertEqual(f, before)
    }

    func testTooSmallIsRefusedAndExplained() {
        var f = FacesFlow()
        XCTAssertEqual(f.apply(.tooSmall), .none)
        XCTAssertFalse(f.hasFirst)
        XCTAssertEqual(f.statusText, "That area is not flat enough to fit. Tap a larger flat face.")
        // The next good face goes back to the normal prompt.
        XCTAssertEqual(f.apply(.face), .storeFirst)
        XCTAssertEqual(f.statusText, "Tap the opposite face.")
        // Too small as the second face keeps the first.
        XCTAssertEqual(f.apply(.tooSmall), .none)
        XCTAssertTrue(f.hasFirst)
        XCTAssertEqual(f.statusText, "That area is not flat enough to fit. Tap a larger flat face.")
        XCTAssertEqual(f.apply(.face), .createMeasurement)
    }

    func testFitterNotReadyShowsPreparingThenRecovers() {
        var f = FacesFlow()
        XCTAssertEqual(f.apply(.notReady), .none)
        XCTAssertEqual(f.statusText, "Preparing the model.")
        f.fitterReady()
        XCTAssertEqual(f.statusText, "Tap a flat face.")
        _ = f.apply(.face)
        _ = f.apply(.notReady)
        f.fitterReady()
        XCTAssertEqual(f.statusText, "Tap the opposite face.")
    }

    func testFitterReadyLeavesOtherMessagesAlone() {
        var f = FacesFlow()
        _ = f.apply(.tooSmall)
        f.fitterReady()
        XCTAssertEqual(f.statusText, "That area is not flat enough to fit. Tap a larger flat face.")
    }

    func testUnavailableAndReset() {
        var f = FacesFlow()
        _ = f.apply(.face)
        XCTAssertEqual(f.apply(.unavailable), .none)
        XCTAssertEqual(f.statusText, "Faces cannot be fitted on this model. Use Points.")
        f.reset()
        XCTAssertEqual(f, FacesFlow())
    }
}

final class MeasureRowTextTests: XCTestCase {
    private func face(normal: SIMD3<Double>, at point: SIMD3<Double>, rms: Double = 0.05) -> FittedFace {
        FittedFace(plane: FitPlane(point: point, normal: simd_normalize(normal)), areaMM2: 1000, rmsMM: rms,
                   triangles: [], seedTriangle: 0, isTooSmall: false)
    }

    private func measurement(angleDegrees: Double, rms: Double = 0.05) -> SnugMeasurement {
        let a = face(normal: [0, 1, 0], at: [0, 0, 0], rms: rms)
        let t = angleDegrees * .pi / 180
        let b = face(normal: [sin(t), cos(t), 0], at: [0, 0.05, 0])
        return SnugMeasurement(label: "M1", faceToFace: FaceToFace(a: a, b: b))
    }

    func testPointMeasurementRow() {
        let m = SnugMeasurement(label: "M2", pointA: [0, 0, 0], pointB: [0.1, 0, 0])
        let row = MeasureRowText.model(for: m, unit: .mm)
        XCTAssertEqual(row, MeasureRowModel(glyph: "ruler", label: "M2", distance: "100.0 mm", details: []))
    }

    func testOldFormatPointMeasurementStillRendersAsPoints() throws {
        let json = """
        [{"distanceMM":100,"id":"11111111-1111-1111-1111-111111111111","label":"M1","pointA":[0,0,0],"pointB":[0.1,0,0]}]
        """
        let m = try JSONDecoder().decode([SnugMeasurement].self, from: Data(json.utf8))[0]
        let row = MeasureRowText.model(for: m, unit: .inch)
        XCTAssertEqual(row.glyph, "ruler")
        XCTAssertEqual(row.distance, "3.937 in")
        XCTAssertTrue(row.details.isEmpty)
    }

    func testParallelFaceMeasurementHasNoDetails() {
        let row = MeasureRowText.model(for: measurement(angleDegrees: 0), unit: .mm)
        XCTAssertEqual(row.glyph, "square.split.2x1")
        XCTAssertEqual(row.distance, "50.0 mm")
        XCTAssertEqual(row.details, [])
    }

    func testAngleAtTheThresholdIsNotReported() {
        XCTAssertEqual(MeasureRowText.details(for: measurement(angleDegrees: 2), unit: .mm), [])
        XCTAssertFalse(MeasureRowText.details(for: measurement(angleDegrees: 2.5), unit: .mm).isEmpty)
    }

    func testAngleAndSpreadFormatting() {
        // Planes 5 degrees apart: the two centroid-to-plane distances differ, spread is shown as half.
        let m = measurement(angleDegrees: 5)
        let f = m.faces!
        XCTAssertEqual(f.angleDegrees, 5, accuracy: 1e-6)
        let lines = MeasureRowText.details(for: m, unit: .mm)
        XCTAssertEqual(lines.count, 2)
        XCTAssertEqual(lines[0], "Faces are 5.0 degrees from parallel")
        XCTAssertEqual(lines[1], "+/- " + UnitFormat.length(mm: f.spreadMM / 2, unit: .mm))
        XCTAssertTrue(lines[1].hasPrefix("+/- "))
        XCTAssertTrue(lines[1].hasSuffix(" mm"))
        let inch = MeasureRowText.details(for: m, unit: .inch)
        XCTAssertEqual(inch[0], lines[0])
        XCTAssertTrue(inch[1].hasSuffix(" in"))
    }

    func testRoughnessLineAppearsAboveTheThreshold() {
        XCTAssertEqual(MeasureRowText.details(for: measurement(angleDegrees: 0, rms: 0.5), unit: .mm), [])
        let lines = MeasureRowText.details(for: measurement(angleDegrees: 0, rms: 0.8), unit: .mm)
        XCTAssertEqual(lines, ["Surface roughness 0.8 mm"])
        let inch = MeasureRowText.details(for: measurement(angleDegrees: 0, rms: 0.8), unit: .inch)
        XCTAssertEqual(inch, ["Surface roughness 0.031 in"])
    }

    func testStoredFaceMeasurementRoundTripsToTheSameRow() throws {
        let m = measurement(angleDegrees: 4, rms: 0.7)
        let data = try JSONEncoder().encode([m])
        let back = try JSONDecoder().decode([SnugMeasurement].self, from: data)[0]
        XCTAssertEqual(back.kind, .faces)
        XCTAssertEqual(MeasureRowText.model(for: back, unit: .mm), MeasureRowText.model(for: m, unit: .mm))
    }

    func testOnlyPointsAreAdjustable() {
        XCTAssertTrue(MeasureAdjust.isAdjustable(SnugMeasurement(label: "M1", pointA: [0, 0, 0], pointB: [1, 0, 0])))
        XCTAssertFalse(MeasureAdjust.isAdjustable(measurement(angleDegrees: 0)))
    }

    func testHighlightFromFittedFace() throws {
        let mesh = FaceFitFixtures.box(size: [0.1, 0.06, 0.04], n: 10)
        let fitter = FaceFitter(mesh: mesh)
        let face = try XCTUnwrap(fitter.fit(seed: [0.05, 0.06, 0.02]))
        let h = FaceHighlight.make(face, mesh: mesh)
        XCTAssertEqual(h.corners.count, face.triangles.count * 3)
        XCTAssertEqual(h.normal.y, 1, accuracy: 1e-5)
        // Every corner lies on the top face.
        for c in h.corners { XCTAssertEqual(c.y, 0.06, accuracy: 1e-5) }
    }
}
