import SwiftUI
import UIKit

@main
struct SnugApp: App {
    @State private var store = ScanStore()

    init() {
        func rounded(_ style: UIFont.TextStyle, _ weight: UIFont.Weight) -> UIFont {
            let base = UIFont.systemFont(ofSize: UIFont.preferredFont(forTextStyle: style).pointSize, weight: weight)
            return base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: 0) } ?? base
        }
        let appearance = UINavigationBarAppearance()
        appearance.configureWithTransparentBackground()
        appearance.backgroundColor = Theme.UIColors.background
        appearance.shadowColor = .clear
        appearance.largeTitleTextAttributes = [.font: rounded(.largeTitle, .bold), .foregroundColor: Theme.UIColors.textPrimary]
        appearance.titleTextAttributes = [.font: rounded(.headline, .semibold), .foregroundColor: Theme.UIColors.textPrimary]
        let navigationBar = UINavigationBar.appearance()
        navigationBar.standardAppearance = appearance
        navigationBar.scrollEdgeAppearance = appearance
        navigationBar.compactAppearance = appearance
        navigationBar.tintColor = Theme.UIColors.accent
    }

    var body: some Scene {
        WindowGroup {
            ScanListView()
                .environment(store)
                .tint(Theme.Colors.accent)
                // Backfill metrics, quality and thumbnails for scans that lack them,
                // one scan at a time, then reload so the gallery shows the results.
                .task {
                    await ScanPostProcessor.backfill(store.scans)
                    store.reload()
                }
        }
    }
}
