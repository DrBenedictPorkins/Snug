import SwiftUI
import UIKit
import XCTest
@testable import Snug

final class ThemeTests: XCTestCase {
    private var saved: Any?

    override func setUp() {
        super.setUp()
        saved = UserDefaults.standard.object(forKey: Theme.storageKey)
    }

    override func tearDown() {
        if let saved {
            UserDefaults.standard.set(saved, forKey: Theme.storageKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Theme.storageKey)
        }
        super.tearDown()
    }

    // MARK: Helpers

    private static let light = UITraitCollection(userInterfaceStyle: .light)
    private static let dark = UITraitCollection(userInterfaceStyle: .dark)

    private struct RGBA: Hashable {
        let r: Int, g: Int, b: Int, a: Int
    }

    private static func rgba(_ color: UIColor, _ traits: UITraitCollection) -> RGBA {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: &a)
        return RGBA(r: Int((r * 255).rounded()), g: Int((g * 255).rounded()),
                    b: Int((b * 255).rounded()), a: Int((a * 255).rounded()))
    }

    private static func hex(_ value: UInt32) -> RGBA {
        RGBA(r: Int((value >> 16) & 0xFF), g: Int((value >> 8) & 0xFF), b: Int(value & 0xFF), a: 255)
    }

    private static func colors(_ p: ThemePalette) -> [(String, UIColor)] {
        [("background", p.background), ("surface", p.surface), ("separator", p.separator),
         ("textPrimary", p.textPrimary), ("textSecondary", p.textSecondary), ("accent", p.accent),
         ("accentText", p.accentText), ("onAccent", p.onAccent), ("fill", p.fill), ("good", p.good),
         ("check", p.check), ("poor", p.poor), ("onCheck", p.onCheck), ("shadow", p.shadow)]
    }

    /// WCAG relative luminance of an opaque colour, or of `color` composited over `base`.
    private static func luminance(_ color: UIColor, over base: UIColor, _ traits: UITraitCollection) -> Double {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        var br: CGFloat = 0, bg: CGFloat = 0, bb: CGFloat = 0, ba: CGFloat = 0
        color.resolvedColor(with: traits).getRed(&r, green: &g, blue: &b, alpha: &a)
        base.resolvedColor(with: traits).getRed(&br, green: &bg, blue: &bb, alpha: &ba)
        func channel(_ c: CGFloat, _ under: CGFloat) -> Double {
            let v = Double(c * a + under * (1 - a))
            return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(r, br) + 0.7152 * channel(g, bg) + 0.0722 * channel(b, bb)
    }

    private static func contrast(_ fg: UIColor, on bg: UIColor, _ traits: UITraitCollection) -> Double {
        let a = luminance(fg, over: bg, traits), b = luminance(bg, over: bg, traits)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    // MARK: Persistence

    func testDefaultIsWorkshop() {
        UserDefaults.standard.removeObject(forKey: Theme.storageKey)
        XCTAssertEqual(Theme.current, .workshop)
    }

    func testUnknownStoredValueFallsBackToWorkshop() {
        UserDefaults.standard.set("no-such-theme", forKey: Theme.storageKey)
        XCTAssertEqual(Theme.current, .workshop)
    }

    func testPersistenceRoundTrip() {
        for theme in AppTheme.allCases {
            UserDefaults.standard.set(theme.rawValue, forKey: Theme.storageKey)
            XCTAssertEqual(Theme.current, theme)
            XCTAssertEqual(AppTheme(rawValue: UserDefaults.standard.string(forKey: Theme.storageKey) ?? ""), theme)
        }
    }

    func testStoredValuesAreStable() {
        XCTAssertEqual(AppTheme.allCases.map(\.rawValue), ["workshop", "futuristic", "modern", "clean"])
        XCTAssertEqual(AppTheme.allCases.map(\.displayName), ["Workshop", "Futuristic", "Modern iOS", "Clean & Slick"])
    }

    func testAccessorsFollowActiveTheme() {
        for theme in AppTheme.allCases {
            UserDefaults.standard.set(theme.rawValue, forKey: Theme.storageKey)
            let p = theme.palette
            XCTAssertEqual(Theme.Radius.card, p.cardRadius)
            XCTAssertEqual(Theme.Radius.chip, p.chipRadius)
            XCTAssertEqual(Theme.Radius.panel, p.panelRadius)
            XCTAssertEqual(Theme.Fonts.numeral, p.numeral)
            XCTAssertEqual(Self.rgba(Theme.UIColors.accent, Self.light), Self.rgba(p.accent, Self.light))
            XCTAssertEqual(Self.rgba(Theme.UIColors.background, Self.dark), Self.rgba(p.background, Self.dark))
            XCTAssertEqual(Self.rgba(Theme.UIColors.thumbnailWell, Self.light), Self.rgba(p.thumbnailWell, Self.light))
        }
    }

    // MARK: Workshop equals the v1.0.0 constants

    func testWorkshopColoursEqualOriginalConstants() throws {
        let expected: [String: (UInt32, UInt32)] = [
            "background": (0xF6F1E7, 0x211D18), "surface": (0xFFFDF8, 0x2C2721),
            "separator": (0xDDD3C2, 0x443D34), "textPrimary": (0x1F1B16, 0xF3EDE2),
            "textSecondary": (0x5E554A, 0xADA396), "accent": (0x1E7A3C, 0x4CD27A),
            "accentText": (0x16652F, 0x5FD98A), "onAccent": (0xFFFFFF, 0x10261A),
            "fill": (0xEAE3D3, 0x383229), "good": (0x12806A, 0x3FCBA6),
            "check": (0xB7791F, 0xE3A93B), "poor": (0xB3402A, 0xEE7A5F),
            "onCheck": (0xFFFFFF, 0xFFFFFF), "shadow": (0x3C2D14, 0x000000),
        ]
        let p = AppTheme.workshop.palette
        for (name, color) in Self.colors(p) {
            let pair = try XCTUnwrap(expected[name], name)
            XCTAssertEqual(Self.rgba(color, Self.light), Self.hex(pair.0), "\(name) light")
            XCTAssertEqual(Self.rgba(color, Self.dark), Self.hex(pair.1), "\(name) dark")
        }
        XCTAssertEqual(Self.rgba(p.thumbnailWell, Self.light), Self.hex(0xE9DFC9))
        XCTAssertEqual(Self.rgba(p.thumbnailWell, Self.dark), Self.hex(0xE9DFC9))
    }

    func testWorkshopTypeAndShapeEqualOriginalConstants() {
        let p = AppTheme.workshop.palette
        XCTAssertEqual(p.title, Font.system(.largeTitle, design: .rounded, weight: .bold))
        XCTAssertEqual(p.sectionTitle, Font.system(.title3, design: .rounded, weight: .bold))
        XCTAssertEqual(p.cardTitle, Font.system(.subheadline, design: .rounded, weight: .semibold))
        XCTAssertEqual(p.button, Font.system(.body, design: .rounded, weight: .semibold))
        XCTAssertEqual(p.body, Font.system(.body))
        XCTAssertEqual(p.caption, Font.system(.caption, weight: .medium))
        XCTAssertEqual(p.numeral, Font.system(.title3, design: .monospaced, weight: .semibold))
        XCTAssertEqual(p.numeralSmall, Font.system(.footnote, design: .monospaced, weight: .medium))
        XCTAssertEqual([p.chipRadius, p.cardRadius, p.panelRadius], [14, 18, 28])
        XCTAssertEqual(p.cardEdgeWidth, 1)
        XCTAssertEqual(p.cardShadowOpacity, 0.12)
        XCTAssertEqual(p.cardShadowRadius, 6)
        XCTAssertEqual(p.cardShadowY, 2)
        XCTAssertEqual(p.navigationDesign, .rounded)
        XCTAssertEqual(p.navigationLargeTitleWeight, .bold)
        XCTAssertEqual(p.navigationTitleWeight, .semibold)
        XCTAssertNil(p.colorScheme)
        XCTAssertEqual(p.controlStyle, .filled)
        XCTAssertEqual(p.cardStyle, .elevated)
        XCTAssertFalse(p.primaryButtonCapsule)
        XCTAssertEqual(p.newScanSize, 64)
        XCTAssertEqual(p.newScanRadius, 22)
        XCTAssertEqual(p.newScanShadowOpacity, 0.35)
        XCTAssertEqual(p.panelShadowOpacity, 0.18)
        XCTAssertEqual(p.panelEdgeWidth, 0)
        // Roles that were the plain accent / text colours before themes existed.
        for traits in [Self.light, Self.dark] {
            XCTAssertEqual(Self.rgba(p.sectionTitleColor, traits), Self.rgba(p.textPrimary, traits))
            XCTAssertEqual(Self.rgba(p.tint, traits), Self.rgba(p.accent, traits))
            XCTAssertEqual(Self.rgba(p.barTint, traits), Self.rgba(p.accent, traits))
            XCTAssertEqual(Self.rgba(p.icon, traits), Self.rgba(p.textSecondary, traits))
        }
    }

    func testThemesUseDifferentConstruction() {
        let styles = AppTheme.allCases.map { "\($0.palette.controlStyle)" }
        XCTAssertEqual(Set(styles).count, AppTheme.allCases.count, "every theme draws controls its own way")
        XCTAssertEqual(AppTheme.clean.palette.cardStyle, .flat)
        XCTAssertTrue(AppTheme.modern.palette.primaryButtonCapsule)
        XCTAssertNil(AppTheme.modern.palette.newScanRadius, "Modern iOS New Scan is a circle")
        let backgrounds = Set(AppTheme.allCases.map { Self.rgba($0.palette.background, Self.light) })
        XCTAssertEqual(backgrounds.count, AppTheme.allCases.count)
        // Clean & Slick is untinted: pure white and true black.
        XCTAssertEqual(Self.rgba(AppTheme.clean.palette.background, Self.light), Self.hex(0xFFFFFF))
        XCTAssertEqual(Self.rgba(AppTheme.clean.palette.background, Self.dark), Self.hex(0x000000))
    }

    // MARK: Distinct palettes

    func testThemesHaveDistinctPalettes() {
        for traits in [Self.light, Self.dark] {
            var seen: [[RGBA]: AppTheme] = [:]
            for theme in AppTheme.allCases {
                let key = [theme.palette.background, theme.palette.surface, theme.palette.accent,
                           theme.palette.textPrimary].map { Self.rgba($0, traits) }
                XCTAssertNil(seen[key], "\(theme) repeats \(seen[key].map { "\($0)" } ?? "")")
                seen[key] = theme
            }
        }
        let accents = Set(AppTheme.allCases.map { Self.rgba($0.palette.accent, Self.light) })
        XCTAssertEqual(accents.count, AppTheme.allCases.count, "every theme has its own accent")
        let radii = Set(AppTheme.allCases.map { [$0.palette.chipRadius, $0.palette.cardRadius, $0.palette.panelRadius] })
        XCTAssertEqual(radii.count, AppTheme.allCases.count, "every theme has its own radii")
    }

    func testQualityAndAccentColoursDifferWithinEachTheme() {
        for theme in AppTheme.allCases {
            for traits in [Self.light, Self.dark] {
                let p = theme.palette
                let set = Set([p.accent, p.good, p.check, p.poor].map { Self.rgba($0, traits) })
                XCTAssertEqual(set.count, 4, "\(theme): accent and quality colours must differ")
            }
        }
    }

    func testFuturisticIsAlwaysDark() {
        let p = AppTheme.futuristic.palette
        XCTAssertEqual(p.colorScheme, .dark)
        for (name, color) in Self.colors(p) {
            XCTAssertEqual(Self.rgba(color, Self.light), Self.rgba(color, Self.dark), name)
        }
        XCTAssertLessThan(Self.luminance(p.background, over: p.background, Self.dark), 0.01)
    }

    func testTextContrastInEveryTheme() {
        for theme in AppTheme.allCases {
            let p = theme.palette
            let schemes = p.colorScheme == .dark ? [Self.dark] : [Self.light, Self.dark]
            for traits in schemes {
                let tag = "\(theme) \(traits.userInterfaceStyle == .dark ? "dark" : "light")"
                XCTAssertGreaterThanOrEqual(Self.contrast(p.textPrimary, on: p.background, traits), 7, "\(tag) textPrimary")
                XCTAssertGreaterThanOrEqual(Self.contrast(p.textPrimary, on: p.surface, traits), 7, "\(tag) textPrimary/surface")
                XCTAssertGreaterThanOrEqual(Self.contrast(p.textSecondary, on: p.surface, traits), 3, "\(tag) textSecondary")
                XCTAssertGreaterThanOrEqual(Self.contrast(p.onAccent, on: p.accent, traits), 3, "\(tag) onAccent")
                XCTAssertGreaterThanOrEqual(Self.contrast(p.onCheck, on: p.check, traits), 2, "\(tag) onCheck")
            }
        }
    }

    // MARK: Navigation bar

    @MainActor
    func testNavigationBarAppearanceFollowsTheme() throws {
        defer {
            UserDefaults.standard.removeObject(forKey: Theme.storageKey)
            Theme.applyNavigationBarAppearance()
        }
        for theme in AppTheme.allCases {
            UserDefaults.standard.set(theme.rawValue, forKey: Theme.storageKey)
            Theme.applyNavigationBarAppearance()
            let bar = UINavigationBar.appearance()
            let attrs = bar.standardAppearance.titleTextAttributes
            let fg = try XCTUnwrap(attrs[.foregroundColor] as? UIColor)
            XCTAssertEqual(Self.rgba(fg, Self.dark), Self.rgba(theme.palette.textPrimary, Self.dark), "\(theme)")
            XCTAssertEqual(Self.rgba(try XCTUnwrap(bar.tintColor), Self.light),
                           Self.rgba(theme.palette.tint, Self.light), "\(theme)")
        }
    }
}
