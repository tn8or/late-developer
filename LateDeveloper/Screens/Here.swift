import SwiftUI

/// What is different to say, and to notice, on an iPhone and on a Mac. The screens themselves are shared.
enum Here {
    #if os(macOS)
    static let itAllHappens: LocalizedStringResource = "It all happens on this Mac. Your originals stay as they are."
    static let leaveHimToIt: LocalizedStringResource = "You can close the window. He carries on from the menu bar while the Mac is on power."
    static let anotherGo: LocalizedStringResource = "He’ll have another go in a while."
    static let letHimIn: LocalizedStringResource = "Let him in from System Settings, under Privacy & Security and then Photos."
    static let settings = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos")
    static let whatIsSent: LocalizedStringResource = "Once a week the app can send us numbers about his edits: the style, how much he changed light, colours and crop, whether it was one photo or a series, and whether you kept it, binned it or undid the crop. Plus the app version and that this is a Mac."
    static let device = "Mac"
    #else
    static let itAllHappens: LocalizedStringResource = "It all happens on this phone. Your originals stay as they are."
    static let leaveHimToIt: LocalizedStringResource = "You can leave him to it. He carries on when the phone charges."
    static let anotherGo: LocalizedStringResource = "He’ll have another go next time you charge."
    static let letHimIn: LocalizedStringResource = "Let him in from Settings, under Photos."
    static let settings = URL(string: UIApplication.openSettingsURLString)
    static let whatIsSent: LocalizedStringResource = "Once a week the app can send us numbers about his edits: the style, how much he changed light, colours and crop, whether it was one photo or a series, and whether you kept it, binned it or undid the crop. Plus the app version and that this is an iPhone."
    static let device = "iPhone"
    #endif
}

extension View {
    /// Runs `arrive` when the user comes to the app, and `leave` when they are done with it for now.
    func onVisit(arrive: @escaping () async -> Void, leave: @escaping () async -> Void) -> some View {
        modifier(Visit(arrive: arrive, leave: leave))
    }
}

private struct Visit: ViewModifier {
    let arrive: () async -> Void
    let leave: () async -> Void

    #if os(macOS)
    // A window that is behind another one is still there, so only closing it counts as leaving.
    func body(content: Content) -> some View {
        content
            .onAppear { Task { await arrive() } }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                Task { await arrive() }
            }
            .onDisappear {
                MainWindow.wasClosed()
                Task { await leave() }
            }
    }
    #else
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content.onChange(of: scenePhase, initial: true) { _, phase in
            Task {
                switch phase {
                case .active: await arrive()
                case .background: await leave()
                default: break
                }
            }
        }
    }
    #endif
}
