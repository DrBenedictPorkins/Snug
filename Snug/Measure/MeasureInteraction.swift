import CoreGraphics
import Foundation
import UIKit

// Pure logic for measurement colours, line pattern and press targeting. No UI types except UIColor
// conversion in `MeasureColor.uiColor`.

/// Fixed list of colours a measurement can be drawn in. Persisted by `rawValue`.
enum MeasureColor: String, CaseIterable, Identifiable, Sendable {
    case cyan, blue, magenta, red, orange, yellow, green, white, black

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .cyan: "Cyan"
        case .blue: "Blue"
        case .magenta: "Magenta"
        case .red: "Red"
        case .orange: "Orange"
        case .yellow: "Yellow"
        case .green: "Green"
        case .white: "White"
        case .black: "Black"
        }
    }

    /// sRGB, 0xRRGGBB.
    var hex: UInt32 {
        switch self {
        case .cyan: 0x00C8E6
        case .blue: 0x2563EB
        case .magenta: 0xE0218A
        case .red: 0xE5322D
        case .orange: 0xF28C1B
        case .yellow: 0xF2D21B
        case .green: 0x2FBF5B
        case .white: 0xFFFFFF
        case .black: 0x000000
        }
    }

    static let defaultRegular = MeasureColor.cyan
    static let defaultSelected = MeasureColor.magenta

    /// sRGB components, 0...1.
    var rgb: (r: Double, g: Double, b: Double) {
        (Double((hex >> 16) & 0xFF) / 255, Double((hex >> 8) & 0xFF) / 255, Double(hex & 0xFF) / 255)
    }

    var uiColor: UIColor { UIColor(rgb: hex) }

    /// WCAG relative luminance, 0 (black) to 1 (white).
    var luminance: Double {
        func lin(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let c = rgb
        return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
    }

    /// White or black, whichever contrasts more with this colour. Lines alternate between the two,
    /// so a line stays readable whatever colour is behind it.
    var contrast: MeasureColor {
        let whiteRatio = 1.05 / (luminance + 0.05)
        let blackRatio = (luminance + 0.05) / 0.05
        return whiteRatio > blackRatio ? .white : .black
    }

    /// WCAG contrast ratio between two presets, 1...21.
    static func contrastRatio(_ a: MeasureColor, _ b: MeasureColor) -> Double {
        let hi = max(a.luminance, b.luminance), lo = min(a.luminance, b.luminance)
        return (hi + 0.05) / (lo + 0.05)
    }

    enum Role: String, Identifiable, Sendable {
        case regular, selected
        var id: String { rawValue }
        var title: String { self == .regular ? "Lines" : "Selected" }
    }

    /// Applies a choice for one role. The two roles never share a preset: when the choice equals the
    /// other role's colour, the other role moves to its default, or to the next preset after that default
    /// when the default is the colour just chosen.
    static func applying(_ choice: MeasureColor, to role: Role, regular: MeasureColor, selected: MeasureColor)
        -> (regular: MeasureColor, selected: MeasureColor) {
        switch role {
        case .regular:
            guard choice == selected else { return (choice, selected) }
            return (choice, replacement(forOther: choice, default: defaultSelected))
        case .selected:
            guard choice == regular else { return (regular, choice) }
            return (replacement(forOther: choice, default: defaultRegular), choice)
        }
    }

    private static func replacement(forOther chosen: MeasureColor, default fallback: MeasureColor) -> MeasureColor {
        guard fallback == chosen else { return fallback }
        let all = allCases
        return all[(all.firstIndex(of: fallback)! + 1) % all.count]
    }
}

extension MeasureColor {
    /// White or black, whichever contrasts more with an arbitrary colour.
    static func contrastUIColor(for color: UIColor) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        func lin(_ c: CGFloat) -> CGFloat { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        let l = 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
        return 1.05 / (l + 0.05) > (l + 0.05) / 0.05 ? .white : .black
    }
}

/// Alternating-colour layout of a measurement line.
enum DashLayout {
    struct Dash: Equatable {
        /// Distances from the start of the line.
        var start: Float
        var end: Float
        /// true: measurement colour. false: contrast colour.
        var primary: Bool
    }

    /// Splits a line of `length` into near-equal dashes of about `dash` each, alternating primary and
    /// contrast, starting with primary. At least two dashes, so a very short line still shows both colours.
    static func dashes(length: Float, dash: Float) -> [Dash] {
        guard length > 0, dash > 0 else { return [] }
        let count = max(2, Int((length / dash).rounded()))
        let step = length / Float(count)
        return (0..<count).map { i in
            Dash(start: Float(i) * step, end: i == count - 1 ? length : Float(i + 1) * step, primary: i % 2 == 0)
        }
    }
}

/// Screen-space targeting for a long press.
enum MeasureHit {
    /// Hit radius in points.
    static let radius: CGFloat = 24

    enum Target: Equatable {
        case measurement(UUID)
        case pending
    }

    struct Candidate {
        var id: UUID
        /// Projected end points; nil when a point cannot be projected.
        var a: CGPoint?
        var b: CGPoint?
    }

    /// Distance from `p` to the segment a-b. A zero-length segment is a point.
    static func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared, 0), 1)
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }

    /// The nearest target within `radius`, or nil. The pending point competes with the measurements.
    static func target(at p: CGPoint, candidates: [Candidate], pending: CGPoint?,
                       radius: CGFloat = MeasureHit.radius) -> Target? {
        var best: (target: Target, distance: CGFloat)?
        func consider(_ target: Target, _ d: CGFloat) {
            guard d <= radius else { return }
            if best == nil || d < best!.distance { best = (target, d) }
        }
        for c in candidates {
            guard let a = c.a, let b = c.b else { continue }
            consider(.measurement(c.id), distance(from: p, toSegment: a, b))
        }
        if let pending { consider(.pending, hypot(p.x - pending.x, p.y - pending.y)) }
        return best?.target
    }
}

/// An end point that can be dragged.
enum HandleRef: Equatable {
    case measurement(UUID, EndPoint)
    case pending
}

enum EndPoint: Equatable { case a, b }

/// Whether a measurement's end points may be moved. Only point-to-point measurements are adjustable.
enum MeasureAdjust {
    static func isAdjustable(_ m: SnugMeasurement) -> Bool { m.kind == .points }
}

extension MeasureHit {
    struct Selected {
        var id: UUID
        var a: CGPoint?
        var b: CGPoint?
    }

    /// The end point handle under `p`, within `radius`. Only the selected measurement has handles; the
    /// pending first point always has one. The nearest wins.
    static func handle(at p: CGPoint, selected: Selected?, pending: CGPoint?,
                       radius: CGFloat = MeasureHit.radius) -> HandleRef? {
        var best: (ref: HandleRef, distance: CGFloat)?
        func consider(_ ref: HandleRef, _ point: CGPoint?) {
            guard let point else { return }
            let d = hypot(p.x - point.x, p.y - point.y)
            guard d <= radius else { return }
            if best == nil || d < best!.distance { best = (ref, d) }
        }
        if let selected {
            consider(.measurement(selected.id, .a), selected.a)
            consider(.measurement(selected.id, .b), selected.b)
        }
        consider(.pending, pending)
        return best?.ref
    }
}

/// Placement of the magnifier relative to the finger.
enum LoupeGeometry {
    static let diameter: CGFloat = 120
    /// Space between the finger and the loupe.
    static let gap: CGFloat = 28
    static let margin: CGFloat = 4

    /// Above the finger and centred on it. Below when the top would leave `bounds`. Shifted sideways to stay
    /// inside `bounds` near the left and right edges. Always fully inside `bounds` when they are large enough.
    static func frame(finger: CGPoint, bounds: CGRect) -> CGRect {
        var y = finger.y - gap - diameter
        if y < bounds.minY + margin { y = finger.y + gap }
        if y + diameter > bounds.maxY - margin { y = max(bounds.minY + margin, bounds.maxY - margin - diameter) }
        var x = finger.x - diameter / 2
        x = min(max(x, bounds.minX + margin), max(bounds.minX + margin, bounds.maxX - margin - diameter))
        return CGRect(x: x, y: y, width: diameter, height: diameter)
    }
}

/// What a one-finger touch on the model view turns into.
///
/// Recognisers: orbit pan, tap and one hold recogniser (0.15 s) that tracks the finger afterwards. The hold
/// recogniser fails when the finger moves more than `slop` in its first 0.15 s, so a quick drag orbits; a
/// release before 0.15 s is a tap and picks. From 0.15 s on:
/// - away from any measurement and handle: the loupe opens and the point follows the finger;
/// - near a measurement or a handle: wait. Moving more than `slop` starts the loupe (dragging the handle
///   when the touch began on one, otherwise placing a new point); staying still until 0.5 s asks to delete.
enum GestureRule {
    static let holdDelay: TimeInterval = 0.15
    static let deleteDelay: TimeInterval = 0.5
    static let slop: CGFloat = 10

    enum Action: Equatable {
        case orbit, undecided, loupePlace, handleDrag, deletePrompt
    }

    static func decide(elapsed: TimeInterval, movement: CGFloat, nearHandle: Bool, nearMeasurement: Bool) -> Action {
        if elapsed < holdDelay { return movement > slop ? .orbit : .undecided }
        if nearHandle || nearMeasurement {
            if movement > slop { return nearHandle ? .handleDrag : .loupePlace }
            return elapsed >= deleteDelay ? .deletePrompt : .undecided
        }
        return .loupePlace
    }
}
