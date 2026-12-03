import SwiftUI
import UIKit

/// The themes a person can pick from the gallery menu. The raw value is what is
/// stored under `Theme.storageKey`.
enum AppTheme: String, CaseIterable, Identifiable, Sendable {
    /// Warm paper surfaces, one green accent, rounded type (docs/brand/workshop/index.html). Default.
    case workshop
    /// Always dark, cyan accent, sharp corners, monospaced type.
    case futuristic
    /// Apple system colours and SF Pro; follows light and dark appearance.
    case modern
    /// Near-monochrome with one indigo accent, hairline edges, light type.
    case clean

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .workshop: "Workshop"
        case .futuristic: "Futuristic"
        case .modern: "Modern iOS"
        case .clean: "Clean & Slick"
        }
    }
}

/// How neutral controls (chips, secondary buttons, segmented controls) are drawn.
enum ThemeControlStyle: Sendable {
    /// Neutral fill, accent label on secondary buttons. Workshop.
    case filled
    /// Accent-tinted fill with accent label. Modern iOS.
    case tinted
    /// No fill, hairline outline, monochrome label. Clean & Slick.
    case outlined
    /// Dark fill with an accent outline and accent label. Futuristic.
    case neon
}

/// How a gallery scan card is built.
enum ThemeCardStyle: Sendable {
    /// Surface, edge and shadow around image and text.
    case elevated
    /// No surface or shadow: image edge to edge, text on the page, hairline below.
    case flat
}

/// Every value one theme defines: colours, type, shape, component construction.
struct ThemePalette {
    // Colours. Dynamic UIColors: they resolve against light or dark traits.
    let background: UIColor
    let surface: UIColor
    let separator: UIColor
    let textPrimary: UIColor
    let textSecondary: UIColor
    let accent: UIColor
    let accentText: UIColor
    let onAccent: UIColor
    let fill: UIColor
    let good: UIColor
    let check: UIColor
    let poor: UIColor
    let onCheck: UIColor
    let shadow: UIColor
    /// One fixed colour: a thumbnail is rendered once and shown in both appearances.
    let thumbnailWell: UIColor
    /// Gallery section titles.
    let sectionTitleColor: UIColor
    /// App-wide tint: navigation bar buttons, menus, system controls.
    let tint: UIColor
    /// Icons and labels in the selection action bar.
    let barTint: UIColor
    /// Placeholder and decorative icons.
    let icon: UIColor

    // Type
    let title: Font
    let sectionTitle: Font
    let cardTitle: Font
    let button: Font
    let body: Font
    let caption: Font
    let numeral: Font
    let numeralSmall: Font
    /// Navigation bar titles (UIKit).
    let navigationDesign: UIFontDescriptor.SystemDesign
    let navigationLargeTitleWeight: UIFont.Weight
    let navigationTitleWeight: UIFont.Weight

    // Shape
    let chipRadius: CGFloat
    let cardRadius: CGFloat
    let panelRadius: CGFloat
    /// Card edge width; 0 draws no edge.
    let cardEdgeWidth: CGFloat
    let cardShadowOpacity: Double
    let cardShadowRadius: CGFloat
    let cardShadowY: CGFloat

    // Construction
    let controlStyle: ThemeControlStyle
    let cardStyle: ThemeCardStyle
    /// Primary buttons are capsules instead of chip-radius rectangles.
    let primaryButtonCapsule: Bool
    /// New Scan button: side length, corner radius (nil = circle), accent glow opacity.
    let newScanSize: CGFloat
    let newScanRadius: CGFloat?
    let newScanShadowOpacity: Double
    /// Viewer panel: shadow opacity and top edge width (0 = none).
    let panelShadowOpacity: Double
    let panelEdgeWidth: CGFloat

    /// Forced appearance; nil follows the system setting.
    let colorScheme: ColorScheme?
}

extension AppTheme {
    var palette: ThemePalette {
        switch self {
        case .workshop: Self.workshopPalette
        case .futuristic: Self.futuristicPalette
        case .modern: Self.modernPalette
        case .clean: Self.cleanPalette
        }
    }

    private static var workshopPalette: ThemePalette {
        let textPrimary = Theme.uiDynamic(0x1F1B16, 0xF3EDE2)
        let textSecondary = Theme.uiDynamic(0x5E554A, 0xADA396)
        let accent = Theme.uiDynamic(0x1E7A3C, 0x4CD27A)
        return ThemePalette(
            background: Theme.uiDynamic(0xF6F1E7, 0x211D18),
            surface: Theme.uiDynamic(0xFFFDF8, 0x2C2721),
            separator: Theme.uiDynamic(0xDDD3C2, 0x443D34),
            textPrimary: textPrimary,
            textSecondary: textSecondary,
            accent: accent,
            accentText: Theme.uiDynamic(0x16652F, 0x5FD98A),
            onAccent: Theme.uiDynamic(0xFFFFFF, 0x10261A),
            fill: Theme.uiDynamic(0xEAE3D3, 0x383229),
            good: Theme.uiDynamic(0x12806A, 0x3FCBA6),
            check: Theme.uiDynamic(0xB7791F, 0xE3A93B),
            poor: Theme.uiDynamic(0xB3402A, 0xEE7A5F),
            onCheck: Theme.uiDynamic(0xFFFFFF, 0xFFFFFF),
            shadow: Theme.uiDynamic(0x3C2D14, 0x000000),
            thumbnailWell: UIColor(rgb: 0xE9DFC9),
            sectionTitleColor: textPrimary,
            tint: accent,
            barTint: accent,
            icon: textSecondary,
            title: .system(.largeTitle, design: .rounded, weight: .bold),
            sectionTitle: .system(.title3, design: .rounded, weight: .bold),
            cardTitle: .system(.subheadline, design: .rounded, weight: .semibold),
            button: .system(.body, design: .rounded, weight: .semibold),
            body: .system(.body),
            caption: .system(.caption, weight: .medium),
            numeral: .system(.title3, design: .monospaced, weight: .semibold),
            numeralSmall: .system(.footnote, design: .monospaced, weight: .medium),
            navigationDesign: .rounded,
            navigationLargeTitleWeight: .bold,
            navigationTitleWeight: .semibold,
            chipRadius: 14, cardRadius: 18, panelRadius: 28,
            cardEdgeWidth: 1, cardShadowOpacity: 0.12, cardShadowRadius: 6, cardShadowY: 2,
            controlStyle: .filled, cardStyle: .elevated, primaryButtonCapsule: false,
            newScanSize: 64, newScanRadius: 22, newScanShadowOpacity: 0.35,
            panelShadowOpacity: 0.18, panelEdgeWidth: 0,
            colorScheme: nil)
    }

    /// Always dark: the same value in both appearances, and the app is forced dark.
    private static var futuristicPalette: ThemePalette {
        func c(_ hex: UInt32) -> UIColor { UIColor(rgb: hex) }
        return ThemePalette(
            background: c(0x05080D),
            surface: c(0x0C141D),
            separator: c(0x1D3446),
            textPrimary: c(0xE8F8FF),
            textSecondary: c(0x86A0B4),
            accent: c(0x00E5FF),
            accentText: c(0x48EDFF),
            onAccent: c(0x00141A),
            fill: c(0x122230),
            good: c(0x2BFF88),
            check: c(0xFFC400),
            poor: c(0xFF3D71),
            onCheck: c(0x1A1200),
            shadow: c(0x00E5FF),
            thumbnailWell: c(0x0E1824),
            sectionTitleColor: c(0xE8F8FF),
            tint: c(0x00E5FF),
            barTint: c(0x00E5FF),
            icon: c(0x48EDFF),
            title: .system(.largeTitle, weight: .heavy).width(.expanded),
            sectionTitle: .system(.title3, design: .monospaced, weight: .bold),
            cardTitle: .system(.subheadline, design: .monospaced, weight: .semibold),
            button: .system(.body, design: .monospaced, weight: .bold),
            body: .system(.body),
            caption: .system(.caption, design: .monospaced, weight: .medium),
            numeral: .system(.title3, design: .monospaced, weight: .bold),
            numeralSmall: .system(.footnote, design: .monospaced, weight: .semibold),
            navigationDesign: .monospaced,
            navigationLargeTitleWeight: .bold,
            navigationTitleWeight: .semibold,
            chipRadius: 4, cardRadius: 6, panelRadius: 12,
            cardEdgeWidth: 1, cardShadowOpacity: 0.22, cardShadowRadius: 8, cardShadowY: 0,
            controlStyle: .neon, cardStyle: .elevated, primaryButtonCapsule: false,
            newScanSize: 64, newScanRadius: 6, newScanShadowOpacity: 0.6,
            panelShadowOpacity: 0.3, panelEdgeWidth: 1,
            colorScheme: .dark)
    }

    /// Cool blue-grey grouped look with vivid system blue used freely.
    private static var modernPalette: ThemePalette {
        ThemePalette(
            background: Theme.uiDynamic(0xE6ECF5, 0x0B1018),
            surface: Theme.uiDynamic(0xFFFFFF, 0x19202B),
            separator: Theme.uiDynamic(0xD3DCE8, 0x2A3442),
            textPrimary: .label,
            textSecondary: Theme.uiDynamic(0x566173, 0x9AA6B8),
            accent: .systemBlue,
            accentText: Theme.uiDynamic(0x0062D1, 0x4DA3FF),
            onAccent: .white,
            fill: Theme.uiDynamic(0xDCE8FA, 0x1B2C45),
            good: .systemGreen,
            check: .systemOrange,
            poor: .systemRed,
            onCheck: .white,
            shadow: Theme.uiDynamic(0x1D3A66, 0x000000),
            thumbnailWell: UIColor(rgb: 0xDCE4EF),
            sectionTitleColor: Theme.uiDynamic(0x0062D1, 0x4DA3FF),
            tint: .systemBlue,
            barTint: .systemBlue,
            icon: .systemBlue,
            title: .system(.largeTitle, weight: .heavy),
            sectionTitle: .system(.title2, weight: .bold),
            cardTitle: .system(.subheadline, weight: .bold),
            button: .system(.body, weight: .semibold),
            body: .system(.body),
            caption: .system(.caption, weight: .semibold),
            numeral: .system(.title3, weight: .semibold).monospacedDigit(),
            numeralSmall: .system(.footnote, weight: .medium).monospacedDigit(),
            navigationDesign: .default,
            navigationLargeTitleWeight: .heavy,
            navigationTitleWeight: .bold,
            chipRadius: 12, cardRadius: 24, panelRadius: 32,
            cardEdgeWidth: 0, cardShadowOpacity: 0.10, cardShadowRadius: 12, cardShadowY: 4,
            controlStyle: .tinted, cardStyle: .elevated, primaryButtonCapsule: true,
            newScanSize: 60, newScanRadius: nil, newScanShadowOpacity: 0.4,
            panelShadowOpacity: 0.12, panelEdgeWidth: 0,
            colorScheme: nil)
    }

    /// Pure white or true black, monochrome; the indigo accent marks the primary action only.
    private static var cleanPalette: ThemePalette {
        let ink = Theme.uiDynamic(0x000000, 0xFFFFFF)
        let page = Theme.uiDynamic(0xFFFFFF, 0x000000)
        let accent = Theme.uiDynamic(0x4338CA, 0x8B85FF)
        return ThemePalette(
            background: page,
            surface: page,
            separator: Theme.uiDynamic(0xE5E5E5, 0x2E2E2E),
            textPrimary: ink,
            textSecondary: Theme.uiDynamic(0x737373, 0x8F8F8F),
            accent: accent,
            accentText: ink,
            onAccent: page,
            fill: Theme.uiDynamic(0xF4F4F4, 0x111111),
            good: Theme.uiDynamic(0x1F7A55, 0x4CC38A),
            check: Theme.uiDynamic(0xA16207, 0xE0B24A),
            poor: Theme.uiDynamic(0xB42318, 0xFF6B5E),
            onCheck: page,
            shadow: Theme.uiDynamic(0x000000, 0x000000),
            thumbnailWell: UIColor(rgb: 0xF4F4F4),
            sectionTitleColor: ink,
            tint: ink,
            barTint: ink,
            icon: Theme.uiDynamic(0xA3A3A3, 0x5C5C5C),
            title: .system(.largeTitle, design: .serif, weight: .regular),
            sectionTitle: .system(.title2, design: .serif, weight: .regular),
            cardTitle: .system(.subheadline, weight: .regular),
            button: .system(.subheadline, weight: .medium),
            body: .system(.body, weight: .light),
            caption: .system(.caption2, weight: .regular),
            numeral: .system(.title3, weight: .ultraLight).monospacedDigit(),
            numeralSmall: .system(.caption, weight: .light).monospacedDigit(),
            navigationDesign: .serif,
            navigationLargeTitleWeight: .regular,
            navigationTitleWeight: .regular,
            chipRadius: 0, cardRadius: 0, panelRadius: 0,
            cardEdgeWidth: 0.5, cardShadowOpacity: 0, cardShadowRadius: 0, cardShadowY: 0,
            controlStyle: .outlined, cardStyle: .flat, primaryButtonCapsule: false,
            newScanSize: 56, newScanRadius: 0, newScanShadowOpacity: 0,
            panelShadowOpacity: 0, panelEdgeWidth: 0.5,
            colorScheme: nil)
    }
}

/// Visual identity. Every colour, font and radius used by a screen comes from here.
/// Values come from the active theme (`Theme.current`), stored under `Theme.storageKey`.
/// Views read them when they draw; the app root is rebuilt when the theme changes.
enum Theme {
    /// UserDefaults key holding `AppTheme.rawValue`.
    static let storageKey = "theme"

    /// The persisted theme; Workshop when nothing or an unknown value is stored.
    static var current: AppTheme {
        UserDefaults.standard.string(forKey: storageKey).flatMap(AppTheme.init(rawValue:)) ?? .workshop
    }

    static var palette: ThemePalette { current.palette }

    // MARK: Colours

    enum Colors {
        static var background: Color { Color(uiColor: palette.background) }
        /// Cards, panels, sheets.
        static var surface: Color { Color(uiColor: palette.surface) }
        static var separator: Color { Color(uiColor: palette.separator) }
        static var textPrimary: Color { Color(uiColor: palette.textPrimary) }
        static var textSecondary: Color { Color(uiColor: palette.textSecondary) }
        /// Actions, selection, progress. Never a status colour.
        static var accent: Color { Color(uiColor: palette.accent) }
        /// Small accent-coloured text on a surface or tinted fill.
        static var accentText: Color { Color(uiColor: palette.accentText) }
        /// Label on an accent fill.
        static var onAccent: Color { Color(uiColor: palette.onAccent) }
        /// Neutral fill: chips, badges, segmented track, thumbnail wells.
        static var fill: Color { Color(uiColor: palette.fill) }
        /// Quality only. Never used for actions.
        static var good: Color { Color(uiColor: palette.good) }
        static var check: Color { Color(uiColor: palette.check) }
        static var poor: Color { Color(uiColor: palette.poor) }
        /// Label on a `check` fill.
        static var onCheck: Color { Color(uiColor: palette.onCheck) }
        static var shadow: Color { Color(uiColor: palette.shadow) }
        /// Gallery section titles.
        static var sectionTitle: Color { Color(uiColor: palette.sectionTitleColor) }
        /// App-wide tint for system controls and navigation bar buttons.
        static var tint: Color { Color(uiColor: palette.tint) }
        /// Selection action bar icons and labels.
        static var barTint: Color { Color(uiColor: palette.barTint) }
        /// Placeholder and decorative icons.
        static var icon: Color { Color(uiColor: palette.icon) }
        /// Label on a neutral control (chip, badge) in the theme's control style.
        static var controlLabel: Color {
            switch palette.controlStyle {
            case .filled, .outlined: textPrimary
            case .tinted, .neon: accentText
            }
        }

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
        static var background: UIColor { palette.background }
        static var surface: UIColor { palette.surface }
        static var textPrimary: UIColor { palette.textPrimary }
        static var accent: UIColor { palette.accent }
        /// Thumbnail background. One fixed colour: a thumbnail is rendered once and shown in both appearances.
        static var thumbnailWell: UIColor { palette.thumbnailWell }
    }

    // MARK: Type (system faces; all scale with Dynamic Type)

    enum Fonts {
        /// Screen titles.
        static var title: Font { palette.title }
        /// Section headers such as project names.
        static var sectionTitle: Font { palette.sectionTitle }
        /// Card names.
        static var cardTitle: Font { palette.cardTitle }
        /// Buttons.
        static var button: Font { palette.button }
        static var body: Font { palette.body }
        static var caption: Font { palette.caption }
        /// Every measurement numeral, so digits align in columns.
        static var numeral: Font { palette.numeral }
        /// Measurement numerals in dense rows and on cards.
        static var numeralSmall: Font { palette.numeralSmall }
    }

    // MARK: Shape

    enum Radius {
        static var chip: CGFloat { palette.chipRadius }
        static var card: CGFloat { palette.cardRadius }
        static var panel: CGFloat { palette.panelRadius }
    }

    // MARK: Navigation bar

    /// Applies the active theme to `UINavigationBar.appearance()`. Bars created
    /// afterwards use it, so call this before the views that own them are rebuilt.
    @MainActor
    static func applyNavigationBarAppearance() {
        let p = palette
        func font(_ style: UIFont.TextStyle, _ weight: UIFont.Weight) -> UIFont {
            let base = UIFont.systemFont(ofSize: UIFont.preferredFont(forTextStyle: style).pointSize, weight: weight)
            return base.fontDescriptor.withDesign(p.navigationDesign).map { UIFont(descriptor: $0, size: 0) } ?? base
        }
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        appearance.backgroundColor = p.background
        appearance.shadowColor = .clear
        appearance.largeTitleTextAttributes = [.font: font(.largeTitle, p.navigationLargeTitleWeight),
                                               .foregroundColor: p.textPrimary]
        appearance.titleTextAttributes = [.font: font(.headline, p.navigationTitleWeight),
                                          .foregroundColor: p.textPrimary]
        let navigationBar = UINavigationBar.appearance()
        navigationBar.standardAppearance = appearance
        navigationBar.scrollEdgeAppearance = appearance
        navigationBar.compactAppearance = appearance
        navigationBar.tintColor = p.tint
    }

    // MARK: -

    /// Shape of primary and secondary buttons.
    static var buttonShape: AnyShape {
        palette.primaryButtonCapsule
            ? AnyShape(Capsule())
            : AnyShape(RoundedRectangle(cornerRadius: Radius.chip, style: .continuous))
    }

    static func uiDynamic(_ light: UInt32, _ dark: UInt32) -> UIColor {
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

/// Elevated surface with a 1 px edge and a soft low shadow (edge and shadow per theme).
struct ThemeCard: ViewModifier {
    var radius: CGFloat = Theme.Radius.card

    func body(content: Content) -> some View {
        let p = Theme.palette
        content
            .background(Theme.Colors.surface, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Theme.Colors.separator, lineWidth: p.cardEdgeWidth))
            .shadow(color: Theme.Colors.shadow.opacity(p.cardShadowOpacity), radius: p.cardShadowRadius, y: p.cardShadowY)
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
        .foregroundStyle(Theme.Colors.controlLabel)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background { ThemeControlBackground(shape: Theme.palette.chipRadius == 0 ? AnyShape(Rectangle()) : AnyShape(Capsule())) }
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
            .background(Theme.Colors.accent, in: Theme.buttonShape)
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
    }
}

/// Neutral button: accent-coloured label on the theme's control background.
struct ThemeSecondaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Fonts.button)
            .foregroundStyle(Theme.Colors.accentText)
            .padding(.horizontal, 20)
            .frame(minHeight: 48)
            .background { ThemeControlBackground(shape: Theme.buttonShape) }
            .opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.4)
    }
}

/// Background of a neutral control in the theme's control style: neutral fill (Workshop),
/// tinted fill (Modern iOS), hairline outline (Clean & Slick), fill with accent outline (Futuristic).
struct ThemeControlBackground: View {
    let shape: AnyShape

    var body: some View {
        switch Theme.palette.controlStyle {
        case .filled, .tinted:
            shape.fill(Theme.Colors.fill)
        case .outlined:
            shape.stroke(Theme.Colors.textPrimary.opacity(0.85), lineWidth: 0.75)
        case .neon:
            shape.fill(Theme.Colors.fill)
                .overlay(shape.stroke(Theme.Colors.accent.opacity(0.75), lineWidth: 1))
        }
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
