import SwiftUI
import UIKit

/// The scans a sheet or dialog acts on, by id, so the sheet always reads the store's current values.
struct ScanIDs: Identifiable, Hashable {
    let id = UUID()
    let ids: [Scan.ID]
}

/// Existing projects, Unfiled, or a new project name.
struct MoveToProjectSheet: View {
    let target: ScanIDs
    @Environment(ScanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var newProject = ""
    @State private var errorMessage: String?

    private var scans: [Scan] { store.scans.filter { target.ids.contains($0.id) } }

    var body: some View {
        NavigationStack {
            List {
                Section("Projects") {
                    ForEach(store.projects, id: \.self) { project in
                        row(project, project: project)
                    }
                    row(GalleryLogic.unfiledTitle, project: nil)
                }
                .listRowBackground(Theme.Colors.surface)
                Section("New project") {
                    HStack {
                        TextField("Project name", text: $newProject)
                            .textInputAutocapitalization(.words)
                            .submitLabel(.done)
                            .onSubmit(applyNew)
                        Button("Move", action: applyNew)
                            .buttonStyle(.themeSecondary)
                            .disabled(GalleryLogic.normalized(newProject) == nil)
                    }
                }
                .listRowBackground(Theme.Colors.surface)
            }
            .themeBackground()
            .navigationTitle("Move to project")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .alert("Scan not moved", isPresented: Binding(get: { errorMessage != nil },
                                                          set: { if !$0 { errorMessage = nil } })) {
                Button("OK") {}
            } message: { Text(errorMessage ?? "") }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ title: String, project: String?) -> some View {
        Button { apply(project) } label: {
            HStack {
                Text(title).font(Theme.Fonts.body)
                Spacer()
                if GalleryLogic.allIn(project: project, scans: scans) {
                    Image(systemName: "checkmark").foregroundStyle(Theme.Colors.accent)
                }
            }
        }
        .foregroundStyle(Theme.Colors.textPrimary)
    }

    private func applyNew() {
        guard let name = GalleryLogic.normalized(newProject) else { return }
        apply(name)
    }

    private func apply(_ project: String?) {
        do {
            try store.update(scans) { $0.project = project }
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Tags as toggles. A tag is checked when every scan has it; toggling applies to all.
struct TagSheet: View {
    let target: ScanIDs
    @Environment(ScanStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var newTag = ""
    /// Tags seen while the sheet is open, so one unchecked from the last scan stays listed.
    @State private var seen: Set<String> = []
    @State private var errorMessage: String?

    private var scans: [Scan] { store.scans.filter { target.ids.contains($0.id) } }

    var body: some View {
        NavigationStack {
            List {
                let tags = GalleryLogic.offeredTags(inUse: store.tags, seen: seen)
                if !tags.isEmpty {
                    Section("Tags") {
                        ForEach(tags, id: \.self) { tag in
                            Toggle(tag, isOn: Binding(
                                get: { GalleryLogic.allHave(tag: tag, in: scans) },
                                set: { _ in toggle(tag) }))
                                .foregroundStyle(Theme.Colors.textPrimary)
                        }
                    }
                    .listRowBackground(Theme.Colors.surface)
                }
                Section("New tag") {
                    HStack {
                        TextField("Tag", text: $newTag)
                            .textInputAutocapitalization(.never)
                            .submitLabel(.done)
                            .onSubmit(addNew)
                        Button("Add", action: addNew)
                            .buttonStyle(.themeSecondary)
                            .disabled(GalleryLogic.normalized(newTag) == nil)
                    }
                }
                .listRowBackground(Theme.Colors.surface)
            }
            .themeBackground()
            .navigationTitle("Tags")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .alert("Tags not changed", isPresented: Binding(get: { errorMessage != nil },
                                                            set: { if !$0 { errorMessage = nil } })) {
                Button("OK") {}
            } message: { Text(errorMessage ?? "") }
            .onAppear { seen = Set(store.tags) }
        }
        .presentationDetents([.medium, .large])
    }

    private func toggle(_ tag: String) {
        set(tag, present: GalleryLogic.toggledPresence(of: tag, in: scans))
    }

    private func addNew() {
        guard let tag = GalleryLogic.normalized(newTag) else { return }
        set(tag, present: true)
        newTag = ""
    }

    private func set(_ tag: String, present: Bool) {
        do {
            try store.update(scans) { $0.tags = GalleryLogic.setting(tag, present: present, in: $0.tags) }
            seen.insert(tag)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// System share sheet for the exported files.
struct ShareSheet: UIViewControllerRepresentable {
    let urls: [URL]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: urls, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

struct ShareItems: Identifiable {
    let id = UUID()
    let urls: [URL]
}

/// Blocks the gallery while an export runs.
struct ExportProgressOverlay: View {
    let index: Int
    let total: Int

    var body: some View {
        ZStack {
            Color.black.opacity(0.4).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView().tint(Theme.Colors.accent)
                Text("Exporting \(index) of \(total)").font(Theme.Fonts.numeral).foregroundStyle(Theme.Colors.textPrimary)
            }
            .padding(24)
            .themeCard(radius: Theme.Radius.panel)
        }
        .accessibilityElement(children: .combine)
    }
}
