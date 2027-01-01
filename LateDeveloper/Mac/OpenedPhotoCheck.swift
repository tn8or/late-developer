#if os(macOS) && DEBUG
import SwiftUI

/// So that CI can check that photos open from Finder. Tells when the first one is shown, closes the window, and
/// tells when the next one is shown. See ci/check-opening.sh.
@MainActor
enum OpenedPhotoCheck {
    static func start() {
        Task {
            let first = await nextShown(after: nil)
            tell("First photo: developed")
            windows.forEach { $0.close() }
            try? await Task.sleep(for: .seconds(2))
            tell("Closed:", separator: " ")
            _ = await nextShown(after: first)
            tell("Second photo: developed")
        }
    }

    /// Waits until a developed photo is on the screen, and gives its suggestion.
    private static func nextShown(after earlier: String?) async -> String {
        while true {
            if case .look(let suggestion) = DarkroomModel.shared.screen, suggestion.id != earlier,
               suggestion.photos.contains(where: { $0.recipe != nil }) {
                try? await Task.sleep(for: .seconds(2))   // the window may still be on its way
                return suggestion.id
            }
            try? await Task.sleep(for: .milliseconds(200))
        }
    }

    private static var windows: [NSWindow] { NSApp.windows.filter(\.canBecomeMain) }

    private static func tell(_ what: String, separator: String = ", ") {
        print("\(what)\(separator)policy \(NSApp.activationPolicy().rawValue), windows \(windows.count(where: \.isVisible))")
        fflush(stdout)
    }
}
#endif
