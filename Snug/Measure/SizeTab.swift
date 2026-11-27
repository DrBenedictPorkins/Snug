import SwiftUI

/// Segmented control per the Workshop sheet: neutral track, selected segment on the surface colour.
struct ThemeSegmented<Value: Hashable & Identifiable>: View {
    let options: [Value]
    @Binding var selection: Value
    let title: (Value) -> String
    var label: String

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options) { option in
                let selected = option == selection
                Button {
                    selection = option
                } label: {
                    Text(title(option))
                        .font(Theme.Fonts.cardTitle)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(selected ? Theme.Colors.accentText : Theme.Colors.textSecondary)
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(Theme.Colors.surface)
                                    .shadow(color: Theme.Colors.shadow.opacity(0.18), radius: 1.5, y: 1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Theme.Colors.fill, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// Unit selector shared by the Size and Measurements tabs.
struct UnitPicker: View {
    @Binding var unit: LengthUnit

    var body: some View {
        ThemeSegmented(options: LengthUnit.allCases, selection: $unit, title: { $0.rawValue }, label: "Unit")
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

    @State private var renameID: UUID?
    @State private var renameText = ""

    var body: some View {
        List {
            if scan.hasModel {
                Section {
                    UnitPicker(unit: $unit).panelRow().listRowSeparator(.hidden)
                    HStack {
                        Text(statusText).font(Theme.Fonts.numeralSmall).foregroundStyle(Theme.Colors.textSecondary)
                        Spacer()
                        if session.pending != nil {
                            Button("Clear point") { session.clearPending() }
                                .font(Theme.Fonts.body)
                                .foregroundStyle(Theme.Colors.accentText)
                        }
                    }
                    .panelRow()
                }
            }
            Section {
                if session.measurements.isEmpty {
                    Text("No measurements.").font(Theme.Fonts.body).foregroundStyle(Theme.Colors.textSecondary)
                        .panelRow()
                }
                ForEach(session.measurements) { m in
                    HStack {
                        Text(m.label).font(Theme.Fonts.body).foregroundStyle(Theme.Colors.textPrimary)
                        Spacer()
                        Text(UnitFormat.length(mm: m.distanceMM, unit: unit))
                            .font(Theme.Fonts.numeralSmall).foregroundStyle(Theme.Colors.textPrimary)
                    }
                    .contentShape(Rectangle())
                    .panelRow(m.id == session.selectedID ? Theme.Colors.fill : Theme.Colors.surface)
                    .onTapGesture { session.select(m.id) }
                    .swipeActions(edge: .trailing) {
                        Button(role: .destructive) { session.delete(m.id) } label: { Text("Delete") }
                        Button {
                            renameText = m.label
                            renameID = m.id
                        } label: { Text("Rename") }
                    }
                }
            }
        }
.alert("Rename", isPresented: Binding(
            get: { renameID != nil }, set: { if !$0 { renameID = nil } })) {
            TextField("Label", text: $renameText)
            Button("Cancel", role: .cancel) {}
            Button("Save") {
                if let id = renameID { session.rename(id, to: renameText) }
            }
        }
    }

    private var statusText: String {
        if let e = session.statusError { return e }
        if session.pending != nil { return "Tap the second point." }
        if let id = session.selectedID, let m = session.measurements.first(where: { $0.id == id }) {
            return "\(m.label): \(UnitFormat.length(mm: m.distanceMM, unit: unit))"
        }
        return "Tap two points on the surface."
    }
}
