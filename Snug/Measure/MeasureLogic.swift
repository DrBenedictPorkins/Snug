import Foundation
import simd

/// Pure, UI-free logic for the measure screen.

enum MeasureFormat {
    /// "%.1f mm", locale independent.
    static func mm(_ value: Double) -> String {
        String(format: "%.1f mm", locale: Locale(identifier: "en_US_POSIX"), value)
    }
}

enum MeasureLabels {
    /// Next default label: "M<n>" for points and "F<n>" for faces, with n one above the highest existing
    /// label of that letter, so labels are not reused after a delete. Each letter counts on its own.
    static func nextLabel(existing: [String], mode: MeasureMode = .points) -> String {
        let prefix = mode == .faces ? "F" : "M"
        let highest = existing.compactMap { label -> Int? in
            guard label.hasPrefix(prefix) else { return nil }
            return Int(label.dropFirst())
        }.max() ?? 0
        return "\(prefix)\(highest + 1)"
    }
}

/// The measurements list shows one kind at a time, following the Points / Faces switch.
enum MeasureList {
    static func visible(_ all: [SnugMeasurement], mode: MeasureMode) -> [SnugMeasurement] {
        all.filter { ($0.kind == .faces) == (mode == .faces) }
    }

    static func emptyText(mode: MeasureMode) -> String {
        mode == .faces ? "No face measurements" : "No point measurements"
    }
}

enum ModelSpace {
    /// Placement of a unit-axis (y-up) cylinder of length |b-a| so it spans a to b.
    static func segment(from a: SIMD3<Float>, to b: SIMD3<Float>) -> (center: SIMD3<Float>, rotation: simd_quatf, length: Float) {
        let d = b - a
        let length = simd_length(d)
        let center = (a + b) / 2
        guard length > 0 else { return (center, simd_quatf(angle: 0, axis: [0, 1, 0]), 0) }
        let dir = d / length
        let up = SIMD3<Float>(0, 1, 0)
        let rotation: simd_quatf
        if simd_dot(up, dir) < -0.999999 {
            rotation = simd_quatf(angle: .pi, axis: [1, 0, 0])
        } else {
            rotation = simd_quatf(from: up, to: dir)
        }
        return (center, rotation, length)
    }
}

/// Orbit camera around a target. Y-up. Angles in radians.
struct OrbitCamera: Equatable {
    var target: SIMD3<Float> = .zero
    var yaw: Float = 0.6
    var pitch: Float = 0.4
    var distance: Float = 1
    var minDistance: Float = 0.01
    var maxDistance: Float = 100

    static let maxPitch: Float = 89 * .pi / 180

    var position: SIMD3<Float> {
        target + distance * SIMD3(cos(pitch) * sin(yaw), sin(pitch), cos(pitch) * cos(yaw))
    }

    /// Camera right and up axes in world space.
    var basis: (right: SIMD3<Float>, up: SIMD3<Float>) {
        let forward = simd_normalize(target - position)
        let right = simd_normalize(simd_cross(forward, [0, 1, 0]))
        let up = simd_cross(right, forward)
        return (right, up)
    }

    /// Fits a bounding sphere in view for the given vertical fov and aspect (w/h).
    mutating func frame(center: SIMD3<Float>, radius: Float, verticalFOV: Float, aspect: Float) {
        let r = max(radius, 1e-4)
        let hFOV = 2 * atan(tan(verticalFOV / 2) * max(aspect, 0.1))
        let fov = min(verticalFOV, hFOV)
        target = center
        distance = r / sin(fov / 2) * 1.1
        minDistance = r * 0.02
        maxDistance = r * 30
    }

    /// Screen drag in points. Dragging right rotates the model right.
    mutating func orbit(dx: Float, dy: Float, radiansPerPoint: Float = 0.008) {
        yaw -= dx * radiansPerPoint
        pitch = min(max(pitch + dy * radiansPerPoint, -Self.maxPitch), Self.maxPitch)
    }

    /// Pinch scale: >1 moves closer.
    mutating func zoom(scale: Float) {
        guard scale > 0 else { return }
        distance = min(max(distance / scale, minDistance), maxDistance)
    }

    /// Two-finger drag in points; the scene follows the fingers.
    mutating func pan(dx: Float, dy: Float, viewHeight: Float, verticalFOV: Float) {
        guard viewHeight > 0 else { return }
        let perPoint = 2 * distance * tan(verticalFOV / 2) / viewHeight
        let b = basis
        target += (-b.right * dx + b.up * dy) * perPoint
    }

    /// Clip planes that follow the zoom level so tiny models do not clip.
    func clipPlanes(radius: Float) -> (near: Float, far: Float) {
        (max(distance * 0.02, 1e-5), (distance + radius) * 4)
    }
}
