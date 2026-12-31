#if os(iOS)
import SwiftUI

@main
struct LateDeveloperApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView.forWindow
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                Task { await BackgroundScheduler.shared.submitMissing() }
            }
            if phase != .inactive { Task(priority: .high) { await Darkroom.shared?.people?.mayBeStopped(phase == .background) } }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        _ = WakeLog.shared   // closes runs that a previous process never finished
        BackgroundScheduler.shared.register()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-landscape") { turn() }
        #endif
        return true
    }

    #if DEBUG
    /// For pictures of an iPad on its side, because the simulator can't be turned from the command line.
    private func turn() {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) { print("Not turned: \($0)") }
            }
        }
    }
    #endif
}
#endif
