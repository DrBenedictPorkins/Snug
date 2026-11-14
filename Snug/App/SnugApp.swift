import SwiftUI

@main
struct SnugApp: App {
    @State private var store = ScanStore()

    var body: some Scene {
        WindowGroup {
            ScanListView()
                .environment(store)
        }
    }
}
