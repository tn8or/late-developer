#if os(macOS)
import SwiftUI
import UserNotifications

/// The same screens as on the iPhone in a window, and Dodge in the menu bar when the window is closed.
@main
struct LateDeveloperMacApp: App {
    @NSApplicationDelegateAdaptor private var delegate: MacDelegate

    var body: some Scene {
        Window("Late Developer", id: MainWindow.id) {
            RootView.forWindow.frame(minWidth: 460, minHeight: 640)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 560, height: 820)
        .windowResizability(.contentMinSize)

        MenuBarExtra { DodgeMenu(model: .shared) } label: { MenuBarIcon() }
    }
}

/// Opens the window from places that SwiftUI doesn't reach, such as a notification.
@MainActor
enum MainWindow {
    static let id = "main"
    static var openAction: OpenWindowAction?

    static func open() {
        // Without a window the app has no place in the Dock, so it needs to be brought back first.
        NSApp.setActivationPolicy(.regular)
        openAction?(id: id)
        NSApp.activate()
    }

    /// The system opens the window by itself for a photo from Finder.
    static func wasOpened() {
        guard NSApp.activationPolicy() != .regular else { return }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    static func wasClosed() { NSApp.setActivationPolicy(.accessory) }
}

/// Always there while the app runs, unlike the window.
private struct MenuBarIcon: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(.menuBar)
            .accessibilityLabel("Late Developer")
            .onAppear { MainWindow.openAction = openWindow }
    }
}

@MainActor
final class MacDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = WakeLog.shared   // closes runs that a previous process never finished
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-reopen") { closeAndReopen() }
        #endif
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-smallest") { resize(to: { $0.contentMinSize }) }
        // -window and a size, such as 1400x900.
        if let sides = UserDefaults.standard.string(forKey: "window")?.split(separator: "x").compactMap({ Double($0) }), sides.count == 2 {
            resize(to: { _ in CGSize(width: sides[0], height: sides[1]) })
        }
        #endif
        guard RootView.isRealThing else { return }
        BackgroundScheduler.shared.start()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-tellsOpened") { OpenedPhotoCheck.start() }
        #endif
        if Self.wasOpenedAtLogin { NSApp.windows.filter { $0.canBecomeMain }.forEach { $0.close() } }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { MainWindow.open() }
        return hasVisibleWindows
    }

    /// A click on "something is ready".
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        MainWindow.open()
    }

    #if DEBUG
    /// Such as the smallest window there can be, to see that everything fits.
    private func resize(to size: @escaping (NSWindow) -> CGSize) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            for window in NSApp.windows where window.canBecomeMain {
                window.setContentSize(size(window))
                if let screen = window.screen { window.setFrameTopLeftPoint(CGPoint(x: screen.visibleFrame.minX, y: screen.visibleFrame.maxY)) }
            }
        }
    }

    /// So that CI can check that a closed window comes back. A busy Mac may take long to open one.
    private func closeAndReopen() {
        Task { @MainActor in
            await waitUntil { self.openWindows == 1 }
            print("Opened: policy \(NSApp.activationPolicy().rawValue), windows \(openWindows)")
            NSApp.windows.filter { $0.canBecomeMain }.forEach { $0.close() }
            await waitUntil { self.openWindows == 0 && NSApp.activationPolicy() == .accessory }
            print("Closed: policy \(NSApp.activationPolicy().rawValue), windows \(openWindows)")
            MainWindow.open()
            await waitUntil { self.openWindows == 1 }
            print("Reopened: policy \(NSApp.activationPolicy().rawValue), windows \(openWindows)")
            fflush(stdout)
        }
    }

    private var openWindows: Int { NSApp.windows.count { $0.canBecomeMain && $0.isVisible } }

    /// Goes on after 15 seconds at most, and then what is printed tells what was missing.
    private func waitUntil(_ isSo: () -> Bool) async {
        for _ in 0..<75 where !isSo() { try? await Task.sleep(for: .milliseconds(200)) }
        try? await Task.sleep(for: .seconds(2))   // it should also stay that way
    }
    #endif

    private static var wasOpenedAtLogin: Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent, event.eventID == kAEOpenApplication else { return false }
        return event.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }
}
#endif
