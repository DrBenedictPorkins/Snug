import SwiftUI
import UIKit

/// Visual identity: "Workshop" (docs/brand/workshop/index.html).
/// Warm paper surfaces, one green accent, solid shapes, generous radii.
/// Every colour, font and radius used by a screen comes from here.
enum Theme {
    // MARK: Colours (light, dark)

    enum Colors {
        static let background = dynamic(0xF6F1E7, 0x211D18)
        /// Cards, panels, sheets.
        static let surface = dynamic(0xFFFDF8, 0x2C2721)
        static let separator = dynamic(0xDDD3C2, 0x443D34)
        static let textPrimary = dynamic(0x1F1B16, 0xF3EDE2)
        static let textSecondary = dynamic(0x5E554A, 0xADA396)
        /// Actions, selection, progress. Never a status colour.
        static let accent = dynamic(0x1E7A3C, 0x4CD27A)
        /// Small accent-coloured text on a surface or tinted fill.
        static let accentText = dynamic(0x16652F, 0x5FD98A)
        /// Label on an accent fill.
        static let onAccent = dynamic(0xFFFFFF, 0x10261A)
        /// Neutral fill: chips, badges, segmented track, thumbnail wells.
        static let fill = dynamic(0xEAE3D3, 0x383229)
        /// Quality only. Never used for actions.
        static let good = dynamic(0x12806A, 0x3FCBA6)
        static let check = dynamic(0xB7791F, 0xE3A93B)
        static let poor = dynamic(0xB3402A, 0xEE7A5F)
        static let shadow = dynamic(0x3C2D14, 0x000000)

        static func quality(_ verdict: ScanQuality.Verdict) -> Color {
            switch verdict {
            case .good: good
            case .check: check
            case .poor: poor
            }
        }
    }

    /// UIKit counterparts for RealityKit / UIKit surfaces.
    enum UIColors {
        static let background = uiDynamic(0xF6F1E7, 0x211D18)
        static let surface = uiDynamic(0xFFFDF8, 0x2C2721)
        static let textPrimary = uiDynamic(0x1F1B16, 0xF3EDE2)
        static let accent = uiDynamic(0x1E7A3C, 0x4CD27A)
        /// Thumbnail background. One fixed colour: a thumbnail is rendered once and shown in both appearances.
        static let thumbnailWell = UIColor(rgb: 0xE9DFC9)
    }

    // MARK: Type (system faces; all scale with Dynamic Type)

    enum Fonts {
        /// Screen titles. SF Rounded Bold.
        static let title = Font.system(.largeTitle, design: .rounded, weight: .bold)
        /// Section headers such as project names.
        static let sectionTitle = Font.system(.title3, design: .rounded, weight: .bold)
        /// Card names.
        static let cardTitle = Font.system(.subheadline, design: .rounded, weight: .semibold)
        /// Buttons.
        static let button = Font.system(.body, design: .rounded, weight: .semibold)
        static let body = Font.system(.body)
        static let caption = Font.system(.caption, weight: .medium)
        /// Every measurement numeral, so digits align in columns.
        static let numeral = Font.system(.title3, design: .monospaced, weight: .semibold)
        /// Measurement numerals in dense rows and on cards.
        static let numeralSmall = Font.system(.footnote, design: .monospaced, weight: .medium)
    }

    // MARK: Shape

    enum Radius {
        static let chip: CGFloat = 14
        static let card: CGFloat = 18
        static let panel: CGFloat = 28
    }

    // MARK: -

    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: uiDynamic(light, dark))
    }

    private static func uiDynamic(_ light: UInt32, _ dark: UInt32) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? UIColor(rgb: dark) : UIColor(rgb: light) }
    }
}

extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
                  blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }
}

// MARK: - Components

/// Elevated surface with a warm 1 px edge and a soft low shadow.
struct ThemeCard: ViewModifier {
    var radius: CGFloat = Theme.Radius.card

    func body(content: Content) -> some View {
        content
            .background(Theme.Colors.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Theme.Colors.separator, lineWidth: 1))
            .shadow(color: Theme.Colors.shadow.opacity(0.12), radius: 6, y: 2)
    }
}

extension View {
    func themeCard(radius: CGFloat = Theme.Radius.card) -> some View { modifier(ThemeCard(radius: radius)) }

    /// Screen background behind scrolling content.
    func themeBackground() -> some View {
        scrollContentBackground(.hidden).background(Theme.Colors.background.ignoresSafeArea())
    }
}

/// Small neutral capsule: status chips and badges.
struct ThemeChip: View {
    let text: String
    var systemImage: String?

    var body: some View {
        HStack(spacing: 5) {
            if let systemImage { Image(systemName: systemImage) }
            Text(text)
        }
        .font(Theme.Fonts.caption)
        .foregroundStyle(Theme.Colors.textPrimary)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Theme.Colors.fill, in: Capsule())
    }
}

/// Filled accent button.
struct ThemePrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Fonts.button)
            .foregroundStyle(Theme.Colors.onAccent)
            .padding(.horizontal, 20)
            .frame(minHeight: 48)
            .background(Theme.Colors.accent, in: RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
    }
}

/// Neutral filled button with accent-coloured label.
struct ThemeSecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Fonts.button)
            .foregroundStyle(Theme.Colors.accentText)
            .padding(.horizontal, 20)
            .frame(minHeight: 48)
            .background(Theme.Colors.fill, in: RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous))
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
    }
}

extension ButtonStyle where Self == ThemePrimaryButtonStyle {
    static var themePrimary: ThemePrimaryButtonStyle { ThemePrimaryButtonStyle() }
}

extension ButtonStyle where Self == ThemeSecondaryButtonStyle {
    static var themeSecondary: ThemeSecondaryButtonStyle { ThemeSecondaryButtonStyle() }
}

/// Quality is coded by shape as well as colour: circle = good, triangle = check, diamond = poor.
struct QualityMark: View {
    let verdict: ScanQuality.Verdict
    var size: CGFloat = 14

    var body: some View {
        Image(systemName: Self.symbol(verdict))
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(Theme.Colors.quality(verdict))
            .accessibilityLabel(Self.label(verdict))
    }

    static func symbol(_ verdict: ScanQuality.Verdict) -> String {
        switch verdict {
        case .good: "checkmark.circle.fill"
        case .check: "exclamationmark.triangle.fill"
        case .poor: "xmark.diamond.fill"
        }
    }

    static func label(_ verdict: ScanQuality.Verdict) -> String {
        switch verdict {
        case .good: "Quality: Good"
        case .check: "Quality: Check"
        case .poor: "Quality: Poor"
        }
    }
}
