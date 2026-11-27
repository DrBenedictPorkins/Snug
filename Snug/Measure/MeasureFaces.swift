import Foundation

/// Thresholds for face-to-face measurements.
enum FaceDisplay {
    /// Above this angle between the two faces the row and status line report it.
    static let parallelAngleDegrees: Double = 2
    /// A face whose RMS distance to its plane is above this is reported as rough.
    static let roughnessMM: Double = 0.5
}

enum MeasureMode: String, CaseIterable, Identifiable, Sendable {
    case points, faces
    var id: String { rawValue }
    var title: String { self == .points ? "Points" : "Faces" }
}

/// What a tap in Faces mode found.
enum FaceTapOutcome: Equatable, Sendable {
    /// The fitter is still being built.
    case notReady
    /// The fitter could not be built for this model.
    case unavailable
    /// The tap was not on the surface.
    case noSurface
    /// A face was found but it is too small to trust.
    case tooSmall
    /// A usable face.
    case face
}

/// Status-line state machine for Faces mode. Pure: the session feeds it outcomes.
struct FacesFlow: Equatable, Sendable {
    enum Message: Equatable, Sendable {
        case tapFirst, tapSecond, preparing, tooSmall, unavailable
    }

    enum Action: Equatable, Sendable {
        case none, storeFirst, createMeasurement
    }

    private(set) var hasFirst = false
    private(set) var message = Message.tapFirst

    var statusText: String {
        switch message {
        case .tapFirst: "Tap a flat face."
        case .tapSecond: "Tap the opposite face."
        case .preparing: "Preparing the model."
        case .tooSmall: "That area is not flat enough to fit. Tap a larger flat face."
        case .unavailable: "Faces cannot be fitted on this model. Use Points."
        }
    }

    /// The message that applies when nothing special happened last.
    private var idleMessage: Message { hasFirst ? .tapSecond : .tapFirst }

    mutating func apply(_ outcome: FaceTapOutcome) -> Action {
        switch outcome {
        case .notReady:
            message = .preparing
            return .none
        case .unavailable:
            message = .unavailable
            return .none
        case .noSurface:
            return .none
        case .tooSmall:
            message = .tooSmall
            return .none
        case .face:
            if hasFirst {
                hasFirst = false
                message = .tapFirst
                return .createMeasurement
            }
            hasFirst = true
            message = .tapSecond
            return .storeFirst
        }
    }

    /// The fitter finished building.
    mutating func fitterReady() {
        if message == .preparing { message = idleMessage }
    }

    mutating func reset() {
        hasFirst = false
        message = .tapFirst
    }
}

/// Text of one row in the measurements list.
struct MeasureRowModel: Equatable {
    var glyph: String
    var label: String
    var distance: String
    /// Secondary lines under the row.
    var details: [String]
}

enum MeasureRowText {
    static func model(for m: SnugMeasurement, unit: LengthUnit) -> MeasureRowModel {
        MeasureRowModel(glyph: m.kind == .faces ? "square.split.2x1" : "ruler", label: m.label,
                        distance: UnitFormat.length(mm: m.distanceMM, unit: unit), details: details(for: m, unit: unit))
    }

    /// Angle and spread when the faces are not parallel, roughness when a face is rough. Empty for points.
    static func details(for m: SnugMeasurement, unit: LengthUnit) -> [String] {
        guard m.kind == .faces, let f = m.faces else { return [] }
        var lines: [String] = []
        if f.angleDegrees > FaceDisplay.parallelAngleDegrees {
            lines.append("Faces are \(String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), f.angleDegrees)) degrees from parallel")
            lines.append("+/- " + UnitFormat.length(mm: f.spreadMM / 2, unit: unit))
        }
        let rough = max(f.rmsAMM, f.rmsBMM)
        if rough > FaceDisplay.roughnessMM {
            lines.append("Surface roughness " + UnitFormat.length(mm: rough, unit: unit))
        }
        return lines
    }
}

/// A fitted face as triangles to draw: world metres, three corners per triangle.
struct FaceHighlight: Equatable {
    var corners: [SIMD3<Float>]
    /// Outward unit normal of the face's plane.
    var normal: SIMD3<Float>

    static func make(_ face: FittedFace, mesh: TriangleMesh) -> FaceHighlight {
        var corners: [SIMD3<Float>] = []
        corners.reserveCapacity(face.triangles.count * 3)
        for t in face.triangles {
            let tri = mesh.triangles[t]
            for k in 0..<3 { corners.append(SIMD3<Float>(mesh.positions[Int(tri[k])])) }
        }
        return FaceHighlight(corners: corners, normal: SIMD3<Float>(face.plane.normal))
    }
}
