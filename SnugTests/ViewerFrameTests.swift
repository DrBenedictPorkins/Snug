import XCTest
import RealityKit
@testable import Snug

/// Gate for face fitting: points RealityKit reports for a tap (ViewerController, world metres) must lie in
/// the same frame as MeshLoader's triangles, which FaceFitter works on.
@MainActor
final class ViewerFrameTests: XCTestCase {
    nonisolated(unsafe) static var keep: [(UIWindow, ViewerController)] = []

    private struct Result {
        var boundsDelta: SIMD3<Double>   // max |viewer - mesh| over min and max, per axis, metres
        var hits = 0
        var worstHitMM = 0.0
        var tapMisses = 0
    }

    private func check(_ url: URL, name: String) async throws -> Result {
        let mpu = Double(try await MeshExporter.metersPerUnit(of: url))
        let mesh = try MeshLoader.load(url: url, metersPerUnit: mpu)
        let mb = try XCTUnwrap(MeshGeometry.bounds(mesh))

        let controller = ViewerController()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 400, height: 600)
        controller.arView.frame = window.bounds
        window.addSubview(controller.arView)
        window.makeKeyAndVisible()
        Self.keep.append((window, controller))
        try await controller.load(url: url)
        try await Task.sleep(for: .seconds(1.5))

        let vb = try XCTUnwrap(controller.worldBounds)
        let lo = SIMD3<Double>(vb.min) - mb.min, hi = SIMD3<Double>(vb.max) - mb.max
        var result = Result(boundsDelta: simd_max(abs(lo), abs(hi)))

        let fitter = FaceFitter(mesh: mesh)
        for gx in 1..<24 {
            for gy in 1..<32 {
                let point = CGPoint(x: CGFloat(gx) * 400 / 24, y: CGFloat(gy) * 600 / 32)
                guard let hit = controller.pickPoint(at: point) else { continue }
                result.hits += 1
                if let near = fitter.nearestTriangle(to: SIMD3<Double>(hit)) {
                    result.worstHitMM = max(result.worstHitMM, near.distance * 1000)
                } else {
                    result.tapMisses += 1
                }
            }
        }
        print("FRAME-CHECK \(name) meshBounds=\(mb.min)..\(mb.max) viewerBounds=\(vb.min)..\(vb.max) " +
              "boundsDeltaMM=\(result.boundsDelta * 1000) hits=\(result.hits) worstHitMM=\(result.worstHitMM) " +
              "hitsOffMesh=\(result.tapMisses)")
        return result
    }

    private func assertAgrees(_ r: Result, file: StaticString = #filePath, line: UInt = #line) {
        for axis in 0..<3 { XCTAssertLessThan(r.boundsDelta[axis] * 1000, 0.1, "bounds axis \(axis)", file: file, line: line) }
        XCTAssertGreaterThan(r.hits, 20, file: file, line: line)
        XCTAssertEqual(r.tapMisses, 0, file: file, line: line)
        XCTAssertLessThan(r.worstHitMM, 0.5, file: file, line: line)
    }

    func testYUpFile() async throws {
        let url = try MeasureFaceFixtures.writeUSDZ(MeasureFaceFixtures.stepMesh(), upAxis: "Y")
        assertAgrees(try await check(url, name: "yup"))
    }

    func testYUpFileInCentimetres() async throws {
        let url = try MeasureFaceFixtures.writeUSDZ(MeasureFaceFixtures.stepMesh(), upAxis: "Y", metersPerUnit: 0.01, scale: 100)
        assertAgrees(try await check(url, name: "yup-cm"))
    }

    /// RealityKit rotates a Z-up file into Y-up; MeshLoader applies the stage's upAxis the same way, so the
    /// frames agree. (Before MeshLoader did this, viewer = (x, z, -y) of the loader's coordinates.)
    func testZUpFile() async throws {
        let url = try MeasureFaceFixtures.writeUSDZ(MeasureFaceFixtures.stepMesh(), upAxis: "Z")
        assertAgrees(try await check(url, name: "zup"))
    }

    /// Local only: TEST_RUNNER_SNUG_REAL_MODEL.
    func testRealModelIfProvided() async throws {
        guard let path = ProcessInfo.processInfo.environment["SNUG_REAL_MODEL"],
              FileManager.default.fileExists(atPath: path) else { throw XCTSkip("SNUG_REAL_MODEL not set") }
        assertAgrees(try await check(URL(filePath: path), name: "real"))
    }
}
