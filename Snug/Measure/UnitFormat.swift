import Foundation
import simd

/// Display unit for lengths, areas and volumes. Stored values stay metric.
enum LengthUnit: String, CaseIterable, Identifiable, Sendable {
    case mm
    case inch = "in"

    var id: String { rawValue }
}

/// Pure formatting. Locale independent (en_US_POSIX) so strings are exact.
enum UnitFormat {
    static let mmPerInch = 25.4
    static let cm2PerIn2 = 6.4516
    static let cm3PerIn3 = 16.387064

    private static let posix = Locale(identifier: "en_US_POSIX")

    private static func number(_ value: Double, decimals: Int) -> String {
        String(format: "%.\(decimals)f", locale: posix, value)
    }

    /// mm: "142.3 mm" (1 decimal). in: "5.602 in" (3 decimals).
    static func length(mm: Double, unit: LengthUnit) -> String {
        switch unit {
        case .mm: number(mm, decimals: 1) + " mm"
        case .inch: number(mm / mmPerInch, decimals: 3) + " in"
        }
    }

    /// cm2: "318.0 cm\u{00B2}" (1 decimal). in2: "49.29 in\u{00B2}" (2 decimals).
    static func area(cm2: Double, unit: LengthUnit) -> String {
        switch unit {
        case .mm: number(cm2, decimals: 1) + " cm\u{00B2}"
        case .inch: number(cm2 / cm2PerIn2, decimals: 2) + " in\u{00B2}"
        }
    }

    /// cm3: "214.0 cm\u{00B3}" (1 decimal). in3: "13.06 in\u{00B3}" (2 decimals).
    static func volume(cm3: Double, unit: LengthUnit) -> String {
        switch unit {
        case .mm: number(cm3, decimals: 1) + " cm\u{00B3}"
        case .inch: number(cm3 / cm3PerIn3, decimals: 2) + " in\u{00B3}"
        }
    }
}

/// Rows and lines for the Size tab.
enum SizeRows {
    struct Row: Equatable {
        let label: String
        let value: String
    }

    /// Width (X), Depth (Z), Height (Y), Volume (only when defined), Surface area, Triangles.
    /// - metrics nil, model loaded: the three extents from `fallbackExtentsMM` (x, y, z) and nothing else.
    /// - no model: no rows.
    static func rows(metrics: MeshMetrics?, hasModel: Bool, fallbackExtentsMM: SIMD3<Double>?,
                     unit: LengthUnit) -> [Row] {
        guard hasModel else { return [] }
        if let m = metrics {
            var rows = [
                Row(label: "Width", value: UnitFormat.length(mm: m.widthMM, unit: unit)),
                Row(label: "Depth", value: UnitFormat.length(mm: m.depthMM, unit: unit)),
                Row(label: "Height", value: UnitFormat.length(mm: m.heightMM, unit: unit)),
            ]
            if let v = m.volumeCM3 {
                rows.append(Row(label: "Volume", value: UnitFormat.volume(cm3: v, unit: unit)))
            }
            rows.append(Row(label: "Surface area", value: UnitFormat.area(cm2: m.surfaceCM2, unit: unit)))
            rows.append(Row(label: "Triangles", value: String(m.triangles)))
            return rows
        }
        guard let e = fallbackExtentsMM else { return [] }
        return [
            Row(label: "Width", value: UnitFormat.length(mm: e.x, unit: unit)),
            Row(label: "Depth", value: UnitFormat.length(mm: e.z, unit: unit)),
            Row(label: "Height", value: UnitFormat.length(mm: e.y, unit: unit)),
        ]
    }

    /// "Scan quality: Good", one line per reason, then "N of M shots used" when known.
    static func qualityLines(quality: ScanQuality?, reconstruction: ReconstructionStats?) -> [String] {
        var lines: [String] = []
        if let q = quality {
            let verdict: String
            switch q.verdict {
            case .good: verdict = "Good"
            case .check: verdict = "Check"
            case .poor: verdict = "Poor"
            }
            lines.append("Scan quality: \(verdict)")
            lines += q.reasons
        }
        if let r = reconstruction, let used = r.shotsUsed {
            lines.append("\(used) of \(r.shotsTaken) shots used")
        }
        return lines
    }

    static func notReconstructedText(imageCount: Int) -> String {
        "Not reconstructed. \(imageCount) \(imageCount == 1 ? "image" : "images")."
    }
}

/// World-space (metres) bounding box helpers. Same space as measurement points.
enum BoxGeometry {
    struct LabelAnchors: Equatable {
        /// Midpoint of the edge along X at (min Y, max Z).
        var width: SIMD3<Float>
        /// Midpoint of the edge along Z at (max X, min Y).
        var depth: SIMD3<Float>
        /// Midpoint of the edge along Y at (min X, max Z).
        var height: SIMD3<Float>
    }

    static func labelAnchors(min lo: SIMD3<Float>, max hi: SIMD3<Float>) -> LabelAnchors {
        let mid = (lo + hi) / 2
        return LabelAnchors(
            width: [mid.x, lo.y, hi.z],
            depth: [hi.x, lo.y, mid.z],
            height: [lo.x, mid.y, hi.z])
    }

    /// The 12 edges as endpoint pairs.
    static func edges(min lo: SIMD3<Float>, max hi: SIMD3<Float>) -> [(SIMD3<Float>, SIMD3<Float>)] {
        func c(_ x: Bool, _ y: Bool, _ z: Bool) -> SIMD3<Float> {
            [x ? hi.x : lo.x, y ? hi.y : lo.y, z ? hi.z : lo.z]
        }
        var out: [(SIMD3<Float>, SIMD3<Float>)] = []
        for a in [false, true] {
            for b in [false, true] {
                out.append((c(false, a, b), c(true, a, b)))   // along X
                out.append((c(a, false, b), c(a, true, b)))   // along Y
                out.append((c(a, b, false), c(a, b, true)))   // along Z
            }
        }
        return out
    }

    /// Extents in millimetres (x, y, z) from bounds in metres.
    static func extentsMM(min lo: SIMD3<Float>, max hi: SIMD3<Float>) -> SIMD3<Double> {
        (SIMD3<Double>(hi) - SIMD3<Double>(lo)) * 1000
    }
}
