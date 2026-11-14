import SwiftUI
import UIKit

/// Keeps the screen awake while the modified view is on screen.
private struct KeepScreenAwake: ViewModifier {
    func body(content: Content) -> some View {
        content
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}

extension View {
    func keepScreenAwake() -> some View { modifier(KeepScreenAwake()) }
}

/// Shown when the device cannot run capture or reconstruction.
struct UnsupportedView: View {
    let message: String
    var onDone: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            Text(message)
                .multilineTextAlignment(.center)
            Button("Close", action: onDone)
                .buttonStyle(.borderedProminent)
        }
        .padding()
    }
}

/// Formats a remaining-time estimate, e.g. "2 min 5 s".
enum RemainingTimeFormat {
    static func string(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        if total >= 60 { return "\(total / 60) min \(total % 60) s" }
        return "\(total) s"
    }
}
