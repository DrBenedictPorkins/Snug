import SwiftUI

/// Shown on every cold launch: name, version, build, dates, environment and
/// copyright. Closes after `duration` seconds or on a tap. Each theme has its own layout.
struct SplashView: View {
    static let duration: Duration = .seconds(3)
    static let copyright = "© 2026 Mike Akram. All rights reserved."

    var onDismiss: () -> Void
    private let info = BuildInfo()
    private let theme = Theme.current

    var body: some View {
        Group {
            switch theme {
            case .workshop: workshop
            case .futuristic: futuristic
            case .modern: modern
            case .clean: clean
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Theme.Colors.textPrimary)
        .background(Theme.Colors.background.ignoresSafeArea())
        .contentShape(Rectangle())
        .onTapGesture(perform: onDismiss)
        .task {
            try? await Task.sleep(for: Self.duration)
            onDismiss()
        }
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Closes the splash screen")
    }

    private var rows: [(label: String, value: String)] {
        [("Version", info.version),
         ("Build", info.build),
         ("Built", date(info.buildDate)),
         ("Installed", date(info.installDate)),
         ("Environment", info.environment.rawValue)]
    }

    private func date(_ date: Date?) -> String {
        date?.formatted(.dateTime.year().month().day().hour().minute()) ?? "Unknown"
    }

    // MARK: Workshop

    private var workshop: some View {
        VStack(spacing: 24) {
            Spacer()
            VStack(spacing: 6) {
                Text("Snug").font(.system(size: 52, weight: .bold, design: .rounded))
                Text("3D Measure")
                    .font(Theme.Fonts.sectionTitle)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 8) {
                ForEach(rows, id: \.label) { row in
                    GridRow {
                        Text(row.label).foregroundStyle(Theme.Colors.textSecondary)
                        Text(row.value).monospacedDigit()
                    }
                }
            }
            .font(Theme.Fonts.body)
            Spacer()
            footer
                .font(Theme.Fonts.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
                .padding(.bottom, 24)
        }
        .padding(.horizontal, 32)
    }

    // MARK: Futuristic

    private var futuristic: some View {
        ZStack {
            FuturisticGrid()
                .stroke(Theme.Colors.accent.opacity(0.08), lineWidth: 0.5)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 28) {
                Spacer()
                VStack(alignment: .leading, spacing: 10) {
                    Text("SNUG")
                        .font(.system(size: 64, weight: .black).width(.expanded))
                        .tracking(6)
                        .foregroundStyle(Theme.Colors.accent)
                        .shadow(color: Theme.Colors.accent.opacity(0.7), radius: 12)
                    HStack(spacing: 8) {
                        Rectangle().fill(Theme.Colors.accent).frame(width: 28, height: 2)
                        Text("3D MEASURE")
                            .font(.system(.subheadline, design: .monospaced, weight: .semibold))
                            .tracking(2)
                            .foregroundStyle(Theme.Colors.textSecondary)
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(rows, id: \.label) { row in
                        HStack(spacing: 0) {
                            Text(row.label.uppercased())
                                .foregroundStyle(Theme.Colors.textSecondary)
                                .frame(width: 128, alignment: .leading)
                            Text(row.value).foregroundStyle(Theme.Colors.textPrimary)
                        }
                    }
                }
                .font(.system(.footnote, design: .monospaced, weight: .medium))
                .padding(16)
                .overlay(alignment: .topLeading) { CornerBrackets().stroke(Theme.Colors.accent, lineWidth: 1.5) }
                Spacer()
                footer
                    .font(.system(.caption2, design: .monospaced, weight: .medium))
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 24)
            }
            .padding(.horizontal, 28)
        }
    }

    // MARK: Modern iOS

    private var modern: some View {
        VStack(spacing: 28) {
            Spacer()
            VStack(spacing: 14) {
                Image(systemName: "cube.transparent")
                    .font(.system(size: 46, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 96, height: 96)
                    .background(
                        LinearGradient(colors: [Color(uiColor: .systemTeal), Color(uiColor: .systemBlue)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .shadow(color: Theme.Colors.shadow.opacity(0.15), radius: 10, y: 4)
                Text("Snug").font(.system(size: 44, weight: .heavy))
                Text("3D Measure")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(Theme.Colors.accentText)
            }
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    if index > 0 { Divider().padding(.leading, 16) }
                    HStack {
                        Text(row.label)
                        Spacer()
                        Text(row.value).monospacedDigit().foregroundStyle(Theme.Colors.textSecondary)
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                }
            }
            .font(.body)
            .background(Theme.Colors.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
            Spacer()
            footer
                .font(.footnote)
                .foregroundStyle(Theme.Colors.textSecondary)
                .padding(.bottom, 24)
        }
        .padding(.horizontal, 20)
    }

    // MARK: Clean & Slick

    private var clean: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            Text("Snug")
                .font(.system(size: 64, weight: .regular, design: .serif))
                .tracking(-0.5)
            Rectangle()
                .fill(Theme.Colors.textPrimary)
                .frame(width: 32, height: 1)
                .padding(.top, 10)
            Text("3D MEASURE")
                .font(.system(.caption, weight: .medium))
                .tracking(3)
                .foregroundStyle(Theme.Colors.textSecondary)
                .padding(.top, 14)
            VStack(spacing: 0) {
                ForEach(rows, id: \.label) { row in
                    HStack(alignment: .firstTextBaseline) {
                        Text(row.label).foregroundStyle(Theme.Colors.textSecondary)
                        Spacer()
                        Text(row.value).monospacedDigit()
                    }
                    .font(.system(.subheadline, weight: .light))
                    .padding(.vertical, 11)
                    .overlay(alignment: .bottom) { Theme.Colors.separator.frame(height: 0.5) }
                }
            }
            .padding(.top, 48)
            Spacer()
            footer(alignment: .leading)
                .font(.system(.caption2))
                .foregroundStyle(Theme.Colors.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 24)
        }
        .padding(.horizontal, 40)
    }

    // MARK: -

    private var footer: some View { footer(alignment: .center) }

    private func footer(alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 4) {
            Text(Self.copyright)
            Text("Tap to continue")
        }
    }
}

/// Square grid behind the Futuristic splash.
private struct FuturisticGrid: Shape {
    var spacing: CGFloat = 24

    func path(in rect: CGRect) -> Path {
        var path = Path()
        var x = rect.minX
        while x <= rect.maxX {
            path.move(to: CGPoint(x: x, y: rect.minY))
            path.addLine(to: CGPoint(x: x, y: rect.maxY))
            x += spacing
        }
        var y = rect.minY
        while y <= rect.maxY {
            path.move(to: CGPoint(x: rect.minX, y: y))
            path.addLine(to: CGPoint(x: rect.maxX, y: y))
            y += spacing
        }
        return path
    }
}

/// Four corner brackets framing the Futuristic info block.
private struct CornerBrackets: Shape {
    var length: CGFloat = 14

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let l = length
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + l))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + l, y: rect.minY))
        path.move(to: CGPoint(x: rect.maxX - l, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + l))
        path.move(to: CGPoint(x: rect.maxX, y: rect.maxY - l))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX - l, y: rect.maxY))
        path.move(to: CGPoint(x: rect.minX + l, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - l))
        return path
    }
}

#Preview {
    SplashView {}
}
