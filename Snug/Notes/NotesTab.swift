import SwiftUI

/// Notes tab: add a note (typed or dictated), optionally pinned to a point tapped on the model; list with
/// select / edit / delete.
struct NotesTab: View {
    let scan: Scan
    let notes: NotesSession

    private struct Editing: Identifiable {
        /// nil: a new note.
        let noteID: UUID?
        let text: String
        var id: String { noteID?.uuidString ?? "new" }
    }
    @State private var editing: Editing?

    var body: some View {
        List {
            Section {
                if let e = notes.error {
                    Text(e).font(Theme.Fonts.body).foregroundStyle(Theme.Colors.textPrimary).panelRow()
                }
                pinRow.panelRow()
                Button("Add note", systemImage: "square.and.pencil") { editing = Editing(noteID: nil, text: "") }
                    .buttonStyle(.themePrimary)
                    .panelRow()
                    .listRowSeparator(.hidden)
            }
            Section {
                let listed = notes.listed
                if listed.isEmpty {
                    Text("No notes.").font(Theme.Fonts.body).foregroundStyle(Theme.Colors.textSecondary).panelRow()
                }
                ForEach(listed) { note in
                    row(note)
                        .contentShape(Rectangle())
                        .panelRow(note.id == notes.selectedID ? Theme.Colors.fill : Theme.Colors.surface)
                        .onTapGesture { if note.pin != nil { notes.select(note.id) } }
                        .contextMenu {
                            Button("Edit", systemImage: "pencil") { editing = Editing(noteID: note.id, text: note.text) }
                            Button("Delete", systemImage: "trash", role: .destructive) { notes.delete(note.id) }
                        }
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { notes.delete(note.id) } label: { Text("Delete") }
                            Button { editing = Editing(noteID: note.id, text: note.text) } label: { Text("Edit") }
                        }
                }
            }
        }
        .sheet(item: $editing) { e in
            TextEditSheet(title: e.noteID == nil ? "New note" : "Edit note", placeholder: "Note", multiline: true,
                          initial: e.text) { text in
                if let id = e.noteID { notes.edit(id, text: text) } else { notes.add(text) }
            }
        }
    }

    /// States where the next note will be pinned, or how to pin one.
    @ViewBuilder
    private var pinRow: some View {
        if notes.pendingPin != nil {
            HStack {
                Image(systemName: "mappin.and.ellipse").foregroundStyle(Theme.Colors.accentText)
                    .accessibilityHidden(true)
                Text("The next note is pinned to the tapped point.")
                    .font(Theme.Fonts.body).foregroundStyle(Theme.Colors.textPrimary)
                Spacer()
                Button("Remove pin") { notes.clearPin() }
                    .font(Theme.Fonts.body).foregroundStyle(Theme.Colors.accentText)
                    .buttonStyle(.plain)
            }
        } else if scan.hasModel {
            Text("Tap the model to pin the next note to a point.")
                .font(Theme.Fonts.body).foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    private func row(_ note: ScanNote) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(note.text).font(Theme.Fonts.body).foregroundStyle(Theme.Colors.textPrimary)
            HStack(spacing: 6) {
                if note.pin != nil {
                    Image(systemName: "mappin").accessibilityLabel("Pinned")
                }
                Text(note.created.formatted(date: .abbreviated, time: .shortened))
            }
            .font(Theme.Fonts.caption)
            .foregroundStyle(Theme.Colors.textSecondary)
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
