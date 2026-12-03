import SwiftUI
import UIKit

@main
struct SnugApp: App {
    @State private var store = ScanStore()
    /// True until the launch splash closes; a cold launch starts a new process.
    @State private var showSplash = true

    /// The persisted theme (`Theme.storageKey`), written by the gallery menu.
    @AppStorage(Theme.storageKey) private var theme: AppTheme = .workshop
    /// The theme the view tree was last built with. Follows `theme` only after the
    /// navigation bar appearance is applied, so rebuilt bars pick up the new one.
    @State private var renderedTheme = Theme.current

    init() {
        Theme.applyNavigationBarAppearance()
    }

    var body: some Scene {
        WindowGroup {
            ScanListView()
                // A new identity redraws every screen with the new theme's values.
                .id(renderedTheme)
                .environment(store)
                .tint(Theme.Colors.tint)
                .preferredColorScheme(renderedTheme.palette.colorScheme)
                // Backfill metrics, quality and thumbnails for scans that lack them,
                // one scan at a time, then reload so the gallery shows the results.
                .task {
                    // The bundled demo scan, once per install.
                    if SampleScan.installIfNeeded(root: store.root) { store.reload() }
                    await ScanPostProcessor.backfill(store.scans)
                    store.reload()
                }
                .onChange(of: theme) { _, newTheme in
                    Theme.applyNavigationBarAppearance()
                    renderedTheme = newTheme
                }
                .overlay {
                    if showSplash {
                        SplashView { withAnimation(.easeOut(duration: 0.25)) { showSplash = false } }
                            .transition(.opacity)
                    }
                }
        }
    }
}

#if DEBUG
/// Debug builds only: an amber DEV pill, shown on the gallery's build icon.
struct DevBadge: View {
    /// Point size of the label; padding scales with it.
    var size: CGFloat = 11

    var body: some View {
        Text("DEV")
            .font(.system(size: size, weight: .heavy, design: .rounded))
            .foregroundStyle(Theme.Colors.onCheck)
            .padding(.horizontal, size * 6 / 11)
            .padding(.vertical, size * 2 / 11)
            .background(Theme.Colors.check, in: Capsule())
            .fixedSize()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
#endif
