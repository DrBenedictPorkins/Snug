import SwiftUI

/// Version, build, install date and environment of the running binary.
struct AboutView: View {
    private let info = BuildInfo()

    var body: some View {
        List {
            LabeledContent("Version", value: info.version)
            LabeledContent("Build", value: info.build)
            LabeledContent("Build date") { dateText(info.buildDate) }
            LabeledContent("Installed") { dateText(info.installDate) }
            LabeledContent("Environment") { EnvironmentBadge(environment: info.environment) }
        }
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

/// DEV (orange) or PROD (green) capsule.
struct EnvironmentBadge: View {
    let environment: BuildInfo.Environment

    var body: some View {
        Text(environment.rawValue)
            .font(.caption.bold())
            .foregroundStyle(.white)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(environment == .dev ? Color.orange : Color.green, in: Capsule())
    }
}

#Preview {
    NavigationStack { AboutView() }
}
