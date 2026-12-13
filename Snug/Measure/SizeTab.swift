import SwiftUI

/// Segmented control per the Workshop sheet: neutral track, selected segment on the surface colour.
struct ThemeSegmented<Value: Hashable & Identifiable>: View {
    let options: [Value]
    @Binding var selection: Value
    let title: (Value) -> String
    var label: String
    /// SF Symbol shown before each title.
    var icon: ((Value) -> String)? = nil
    /// Segments sized to their content instead of filling the row.
    var compact = false

    var body: some View {
        let style = Theme.palette.controlStyle
        HStack(spacing: 0) {
            ForEach(options) { option in
                let selected = option == selection
                Button {
                    selection = option
                } label: {
                    HStack(spacing: 5) {
                        if let icon { Image(systemName: icon(option)).imageScale(.small) }
                        Text(title(option))
                    }
                    .font(Theme.Fonts.cardTitle)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .foregroundStyle(selected ? Self.selectedLabel(style) : Theme.Colors.textSecondary)
                    .padding(.horizontal, compact ? 12 : 6)
                    .frame(maxWidth: compact ? nil : .infinity, minHeight: 34)
                    .background {
                        if selected {
                            let shape = RoundedRectangle(cornerRadius: max(Theme.Radius.chip - 3, 0), style: .continuous)
                            shape
                                .fill(Self.selectedFill(style))
                                .shadow(color: Theme.Colors.shadow.opacity(style == .filled ? 0.18 : 0), radius: 1.5, y: 1)
                                .overlay {
                                    if style == .neon { shape.strokeBorder(Theme.Colors.accent, lineWidth: 1) }
                                }
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background { ThemeControlBackground(shape: AnyShape(RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous))) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    /// Selected segment: surface (Workshop), accent (Modern iOS), ink (Clean & Slick), dark surface (Futuristic).
    private static func selectedFill(_ style: ThemeControlStyle) -> Color {
        switch style {
        case .filled, .neon: Theme.Colors.surface
        case .tinted: Theme.Colors.accent
        case .outlined: Theme.Colors.textPrimary
        }
    }

    private static func selectedLabel(_ style: ThemeControlStyle) -> Color {
        switch style {
        case .filled, .neon: Theme.Colors.accentText
        case .tinted: Theme.Colors.onAccent
        case .outlined: Theme.Colors.background
        }
    }
}

/// Unit selector shared by the Size and Measurements tabs.
struct UnitPicker: View {
    @Binding var unit: LengthUnit

    var body: some View {
        ThemeSegmented(options: LengthUnit.allCases, selection: $unit, title: { $0.rawValue }, label: "Unit")
    }
}

/// Compact unit selector: a chip showing the current unit that opens a menu of units.
struct UnitMenu: View {
    @Binding var unit: LengthUnit

    var body: some View {
        Menu {
            Picker("Unit", selection: $unit) {
                ForEach(LengthUnit.allCases) { Text($0.rawValue).tag($0) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(unit.rawValue)
                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
            }
            .font(Theme.Fonts.cardTitle)
            .foregroundStyle(Theme.Colors.accentText)
            .padding(.horizontal, 12)
            .frame(minHeight: 40)
            .background { ThemeControlBackground(shape: AnyShape(RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous))) }
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Unit: \(unit.rawValue)")
    }
}

/// Row value split into numeral and unit: "142.3 mm" becomes "142.3" and "mm".
struct SizeValueText: View {
    let value: String

    var body: some View {
        let parts = value.split(separator: " ", maxSplits: 1).map(String.init)
        if parts.count == 2 {
            Text(parts[0]).font(Theme.Fonts.numeral).foregroundStyle(Theme.Colors.textPrimary)
                + Text(" " + parts[1]).font(Theme.Fonts.caption).foregroundStyle(Theme.Colors.textSecondary)
        } else {
            Text(value).font(Theme.Fonts.numeral).foregroundStyle(Theme.Colors.textPrimary)
        }
    }
}

private extension View {
    /// Row on the panel surface with a hairline separator.
    func panelRow(_ background: Color = Theme.Colors.surface) -> some View {
        listRowBackground(background)
            .listRowSeparatorTint(Theme.Colors.separator)
    }
}

/// Size tab: extents, volume, surface area, triangles, scan quality.
struct SizeTab: View {
    let scan: Scan
    let session: MeasureSession
    @Binding var unit: LengthUnit
    let reconstruct: () -> Void
    let reconstructOnMac: () -> Void

    var body: some View {
        List {
            if !scan.hasModel {
                Section {
                    Text(SizeRows.notReconstructedText(imageCount: scan.imageCount))
                        .font(Theme.Fonts.body)
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .panelRow()
                    if scan.imageCount > 0 {
                        Button("Reconstruct", action: reconstruct)
                            .buttonStyle(.themePrimary)
                            .panelRow()
                        Button("Reconstruct on a Mac", systemImage: "desktopcomputer", action: reconstructOnMac)
                            .buttonStyle(.themeSecondary)
                            .panelRow()
                    }
                }
            } else {
                Section { UnitPicker(unit: $unit).panelRow().listRowSeparator(.hidden) }
                let rows = SizeRows.rows(metrics: scan.metadata.metrics, hasModel: true,
                                         fallbackExtentsMM: session.extentsMM, unit: unit)
                if rows.isEmpty && session.isLoading {
                    Section {
                        HStack {
                            ProgressView().tint(Theme.Colors.textSecondary)
                            Text("Loading model.").foregroundStyle(Theme.Colors.textSecondary)
                        }
                        .panelRow()
                    }
                }
                if !rows.isEmpty {
                    Section {
                        ForEach(rows, id: \.label) { row in
                            LabeledContent {
                                SizeValueText(value: row.value)
                            } label: {
                                Text(row.label).font(Theme.Fonts.body).foregroundStyle(Theme.Colors.textSecondary)
                            }
                            .panelRow()
                        }
                    }
                }
                let quality = SizeRows.qualityLines(quality: scan.metadata.quality,
                                                    reconstruction: scan.metadata.reconstruction)
                if !quality.isEmpty {
                    Section {
                        ForEach(Array(quality.enumerated()), id: \.offset) { _, line in
                            qualityLine(line)
                                .panelRow()
                        }
                    }
                }
            }
        }
    }
}

extension SizeTab {
    /// "Scan quality: Good" gets the shape mark and verdict word; every other line is secondary text.
    @ViewBuilder
    fileprivate func qualityLine(_ line: String) -> some View {
        if let verdict = scan.metadata.quality?.verdict, line.hasPrefix("Scan quality: ") {
            HStack(spacing: 8) {
                Text("Scan quality").font(Theme.Fonts.body).foregroundStyle(Theme.Colors.textSecondary)
                Spacer()
                QualityMark(verdict: verdict, size: 16)
                Text(String(line.dropFirst("Scan quality: ".count)))
                    .font(Theme.Fonts.button)
                    .foregroundStyle(Theme.Colors.textPrimary)
            }
        } else {
            Text(line).font(Theme.Fonts.body).foregroundStyle(Theme.Colors.textSecondary)
        }
    }
}

/// Measurements tab: status line, list with select / rename / delete. Behaviour as in ModelViewerView.
struct MeasurementsTab: View {
    let scan: Scan
    let session: MeasureSession
    @Binding var unit: LengthUnit

    @AppStorage("measureColor") private var regularID = MeasureColor.defaultRegular.rawValue
    @AppStorage("measureSelectedColor") private var selectedID = MeasureColor.defaultSelected.rawValue
    private struct Renaming: Identifiable {
        let id: UUID
        let label: String
    }
    @State private var renaming: Renaming?
    @State private var pickingRole: MeasureColor.Role?

    private var regular: MeasureColor { MeasureColor(rawValue: regularID) ?? .defaultRegular }
    private var selected: MeasureColor { MeasureColor(rawValue: selectedID) ?? .defaultSelected }

    private func choose(_ color: MeasureColor, for role: MeasureColor.Role) {
        let next = MeasureColor.applying(color, to: role, regular: regular, selected: selected)
        regularID = next.regular.rawValue
        selectedID = next.selected.rawValue
    }

    var body: some View {
        List {
            if scan.hasModel {
                Section {
                    HStack {
                        ThemeSegmented(options: MeasureMode.allCases,
                                       selection: Binding(get: { session.mode }, set: { session.mode = $0 }),
                                       title: { $0.title }, label: "Mode",
                                       icon: { $0 == .faces ? "square.split.2x1" : "ruler" }, compact: true)
                        Spacer()
                        UnitMenu(unit: $unit)
                    }
                    .panelRow().listRowSeparator(.hidden)
                    HStack(alignment: .top) {
                        statusView
                        Spacer()
                        if session.pending != nil {
                            Button("Clear point") { session.clearPending() }
                                .font(Theme.Fonts.body)
                                .foregroundStyle(Theme.Colors.accentText)
                        }
                    }
                    .panelRow()
                    colourRow.panelRow()
                }
            }
            Section {
                let listed = MeasureList.visible(session.displayMeasurements, mode: session.mode)
                if listed.isEmpty {
                    Text(MeasureList.emptyText(mode: session.mode))
                        .font(Theme.Fonts.body).foregroundStyle(Theme.Colors.textSecondary)
                        .panelRow()
                }
                ForEach(listed) { m in
                    let row = MeasureRowText.model(for: m, unit: unit)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            MeasureSwatch(color: m.id == session.selectedID ? session.selectedColor : session.regularColor,
                                          size: 14)
                            Image(systemName: row.glyph)
                                .font(Theme.Fonts.caption).foregroundStyle(Theme.Colors.textSecondary)
                                .accessibilityHidden(true)
                            Text(row.label).font(Theme.Fonts.body).foregroundStyle(Theme.Colors.textPrimary)
                            Spacer()
                            Text(row.distance)
                                .font(Theme.Fonts.numeralSmall).foregroundStyle(Theme.Colors.textPrimary)
                        }
                        ForEach(row.details, id: \.self) { line in
                            Text(line).font(Theme.Fonts.caption).foregroundStyle(Theme.Colors.textSecondary)
                        }
                    }
                    .contentShape(Rectangle())
                    .panelRow(m.id == session.selectedID ? Theme.Colors.fill : Theme.Colors.surface)
                    .onTapGesture { session.select(m.id) }
                    .contextMenu {
                        Button("Rename", systemImage: "pencil") { renaming = Renaming(id: m.id, label: m.label) }
                        Button("Delete", systemImage: "trash", role: .destructive) { session.deleteCandidate = m.id }
                    }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { session.delete(m.id) } label: { Text("Delete") }
                        Button { renaming = Renaming(id: m.id, label: m.label) } label: { Text("Rename") }
                    }
                }
            }
        }
        .onChange(of: regularID, initial: true) { _, _ in session.setColors(regular: regular, selected: selected) }
        .onChange(of: selectedID) { _, _ in session.setColors(regular: regular, selected: selected) }
        .sheet(item: $pickingRole) { role in
            MeasureColorSheet(role: role, regular: regular, selected: selected) { choose($0, for: role) }
        }
        .sheet(item: $renaming) { r in
            TextEditSheet(title: "Rename measurement", placeholder: "Label", initial: r.label) {
                session.rename(r.id, to: $0)
            }
        }
    }

    /// Two buttons, each opening the preset list for its role.
    private var colourRow: some View {
        HStack(spacing: 12) {
            Text("Colours").font(Theme.Fonts.body).foregroundStyle(Theme.Colors.textSecondary)
            Spacer()
            ForEach([MeasureColor.Role.regular, .selected]) { role in
                Button {
                    pickingRole = role
                } label: {
                    HStack(spacing: 6) {
                        MeasureSwatch(color: role == .regular ? regular : selected, size: 16)
                        Text(role.title).font(Theme.Fonts.cardTitle).foregroundStyle(Theme.Colors.accentText)
                    }
                    .padding(.horizontal, 10)
                    .frame(minHeight: 36)
                    .background { ThemeControlBackground(shape: AnyShape(RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous))) }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(role.title) colour: \((role == .regular ? regular : selected).displayName)")
            }
        }
    }

    /// Headline in the monospaced face, then secondary detail lines.
    private var statusView: some View {
        let lines = session.statusLines(unit: unit)
        return VStack(alignment: .leading, spacing: 2) {
            if let first = lines.first {
                Text(first).font(Theme.Fonts.numeralSmall).foregroundStyle(Theme.Colors.textSecondary)
            }
            ForEach(Array(lines.dropFirst()), id: \.self) { line in
                Text(line).font(Theme.Fonts.caption).foregroundStyle(Theme.Colors.textSecondary)
            }
        }
    }
}

/// Filled circle in a measurement colour with a separator-coloured edge, visible on both appearances.
struct MeasureSwatch: View {
    let color: MeasureColor
    var size: CGFloat = 18

    var body: some View {
        Circle()
            .fill(Color(uiColor: color.uiColor))
            .frame(width: size, height: size)
            .overlay(Circle().strokeBorder(Theme.Colors.separator, lineWidth: 1.5))
            .accessibilityHidden(true)
    }
}

/// Preset list for one role: swatch, name and a check on the current colour.
struct MeasureColorSheet: View {
    let role: MeasureColor.Role
    let regular: MeasureColor
    let selected: MeasureColor
    let choose: (MeasureColor) -> Void

    @Environment(\.dismiss) private var dismiss

    private var current: MeasureColor { role == .regular ? regular : selected }

    var body: some View {
        NavigationStack {
            List(MeasureColor.allCases) { color in
                Button {
                    choose(color)
                    dismiss()
                } label: {
                    HStack(spacing: 12) {
                        MeasureSwatch(color: color, size: 24)
                        Text(color.displayName).font(Theme.Fonts.body).foregroundStyle(Theme.Colors.textPrimary)
                        Spacer()
                        if color == current {
                            Image(systemName: "checkmark").font(Theme.Fonts.button).foregroundStyle(Theme.Colors.accentText)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(color == current ? .isSelected : [])
                .listRowBackground(Theme.Colors.surface)
                .listRowSeparatorTint(Theme.Colors.separator)
            }
            .themeBackground()
            .navigationTitle(role == .regular ? "Line colour" : "Selected colour")
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
}
