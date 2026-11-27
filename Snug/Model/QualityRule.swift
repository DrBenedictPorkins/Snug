import Foundation

/// Verdict rule for a reconstruction (UI_PLAN.qmd section 5).
///
/// Thresholds are placeholders to be tuned from real scans. Comparisons are done
/// in integer percent so a boundary case (exactly 50 %, exactly 10 %) is exact.
enum QualityRule {
    /// Poor when fewer than this percent of shots were used.
    static let poorUsedPercent = 50
    /// Check when more than this percent of shots were skipped or invalid.
    static let checkRejectedPercent = 10

    /// nil when there are no stats or no shots: no verdict, not Good.
    static func evaluate(_ stats: ReconstructionStats?) -> ScanQuality? {
        guard let s = stats, s.shotsTaken > 0 else { return nil }
        let taken = s.shotsTaken
        var poor: [String] = []
        var check: [String] = []

        if s.stitchingIncomplete {
            poor.append("Reconstruction reported that not all images could be stitched together.")
        }
        if let used = s.shotsUsed, used * 100 < taken * poorUsedPercent {
            poor.append("\(used) of \(taken) shots were used.")
        }
        let rejected = s.skippedSamples + s.invalidSamples
        if rejected * 100 > taken * checkRejectedPercent {
            check.append("\(rejected) of \(taken) shots were skipped or invalid.")
        }

        if !poor.isEmpty { return ScanQuality(verdict: .poor, reasons: poor + check) }
        if !check.isEmpty { return ScanQuality(verdict: .check, reasons: check) }
        return ScanQuality(verdict: .good, reasons: [])
    }
}
