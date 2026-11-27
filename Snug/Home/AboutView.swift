import SwiftUI

/// Version, build, install date and environment of the running binary.
struct AboutView: View {
    private let info = BuildInfo()

    var body: some View {
        List {
            LabeledContent("Version", value: info.version)
                .listRowBackground(Theme.Colors.surface)
            LabeledContent("Build", value: info.build)
                .listRowBackground(Theme.Colors.surface)
            LabeledContent("Build date") { dateText(info.buildDate) }
                .listRowBackground(Theme.Colors.surface)
            LabeledContent("Installed") { dateText(info.installDate) }
                .listRowBackground(Theme.Colors.surface)
            LabeledContent("Environment") { EnvironmentBadge(environment: info.environment) }
                .listRowBackground(Theme.Colors.surface)
        }
        .themeBackground()
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func dateText(_ date: Date?) -> some View {
        if let date {
            Text(date, format: .dateTime.year().month().day().hour().minute())
        } else {
            Text("Unknown")
        }
    }
}

/// DEV (amber outline) or PROD capsule.
struct EnvironmentBadge: View {
    let environment: BuildInfo.Environment

    var body: some View {
        Text(environment.rawValue)
            .font(.system(.caption, design: .rounded, weight: .bold))
            .foregroundStyle(Theme.Colors.textPrimary)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Theme.Colors.fill, in: Capsule())
            .overlay(Capsule().strokeBorder(environment == .dev ? Theme.Colors.check : Theme.Colors.separator, lineWidth: 1.5))
    }
}

#Preview {
    NavigationStack { AboutView() }
}
