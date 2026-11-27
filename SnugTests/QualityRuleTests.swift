import XCTest
@testable import Snug

final class QualityRuleTests: XCTestCase {
    private func stats(taken: Int, used: Int?, skipped: Int = 0, invalid: Int = 0,
                       stitching: Bool = false, downsampling: Bool = false) -> ReconstructionStats {
        ReconstructionStats(shotsTaken: taken, shotsUsed: used, skippedSamples: skipped, invalidSamples: invalid,
                            stitchingIncomplete: stitching, automaticDownsampling: downsampling,
                            sparsePoints: nil, keepSurroundings: false)
    }

    func testThresholdConstants() {
        XCTAssertEqual(QualityRule.poorUsedPercent, 50)
        XCTAssertEqual(QualityRule.checkRejectedPercent, 10)
    }

    func testTable() {
        let cases: [(String, ReconstructionStats?, ScanQuality?)] = [
            ("no stats", nil, nil),
            ("no shots", stats(taken: 0, used: 0, stitching: true), nil),
            ("all used", stats(taken: 86, used: 86), ScanQuality(verdict: .good, reasons: [])),
            ("poses missing, nothing else", stats(taken: 86, used: nil), ScanQuality(verdict: .good, reasons: [])),
            ("downsampling alone is not a cause", stats(taken: 86, used: 86, downsampling: true),
             ScanQuality(verdict: .good, reasons: [])),
            ("stitching", stats(taken: 86, used: 86, stitching: true),
             ScanQuality(verdict: .poor, reasons: ["Reconstruction reported that not all images could be stitched together."])),
            ("42 of 86 used (48.8 %)", stats(taken: 86, used: 42),
             ScanQuality(verdict: .poor, reasons: ["42 of 86 shots were used."])),
            ("exactly 50 % used is good", stats(taken: 100, used: 50), ScanQuality(verdict: .good, reasons: [])),
            ("49 of 100 used is poor", stats(taken: 100, used: 49),
             ScanQuality(verdict: .poor, reasons: ["49 of 100 shots were used."])),
            ("79 of 100 used is good (no 80 % cause)", stats(taken: 100, used: 79), ScanQuality(verdict: .good, reasons: [])),
            ("exactly 10 % rejected is good", stats(taken: 100, used: 100, skipped: 6, invalid: 4),
             ScanQuality(verdict: .good, reasons: [])),
            ("11 % rejected is check", stats(taken: 100, used: 100, skipped: 6, invalid: 5),
             ScanQuality(verdict: .check, reasons: ["11 of 100 shots were skipped or invalid."])),
            ("rejected counted with poses missing", stats(taken: 20, used: nil, skipped: 3),
             ScanQuality(verdict: .check, reasons: ["3 of 20 shots were skipped or invalid."])),
            ("70 used plus 20 skipped is check for the skips only", stats(taken: 100, used: 70, skipped: 20),
             ScanQuality(verdict: .check, reasons: ["20 of 100 shots were skipped or invalid."])),
            ("stitching and under half used: two poor reasons", stats(taken: 100, used: 40, stitching: true),
             ScanQuality(verdict: .poor, reasons: ["Reconstruction reported that not all images could be stitched together.",
                                                    "40 of 100 shots were used."])),
            ("poor lists check causes after poor causes", stats(taken: 100, used: 40, skipped: 15, stitching: true),
             ScanQuality(verdict: .poor, reasons: ["Reconstruction reported that not all images could be stitched together.",
                                                    "40 of 100 shots were used.",
                                                    "15 of 100 shots were skipped or invalid."])),
        ]
        for (name, input, expected) in cases {
            XCTAssertEqual(QualityRule.evaluate(input), expected, name)
        }
    }
}
