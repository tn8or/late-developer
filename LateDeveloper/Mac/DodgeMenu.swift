#if os(macOS)
import ServiceManagement
import SwiftUI

struct DodgeMenu: View {
    let model: DarkroomModel

    var body: some View {
        Text(status)
        Button("Open Late Developer") { MainWindow.open() }
        Divider()
        OpenAtLoginToggle()
        Divider()
        Button("Quit Late Developer") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }

    private var status: LocalizedStringResource {
        switch model.screen {
        case .welcome, .refused: "He hasn’t seen your photos yet"
        case .found, .look, .done, .unreadable: "There’s something to look at"
        case .working, .taking: "In the darkroom"
        case .drying: "The next one is hanging up to dry"
        case .question: "He has a question for you"
        case .nothing: BackgroundScheduler.shared.isRunning ? "In the darkroom" : "Nothing worth waking you for"
        }
    }
}

struct OpenAtLoginToggle: View {
    var body: some View {
        Toggle("Open at login", isOn: Binding { LoginItem.shared.isOn } set: {
            LoginItem.shared.set($0)
            DarkroomModel.shared.settle(.login)
        })
    }
}

/// Off until the user turns it on. The system keeps the setting, and it can be changed in System Settings too.
@MainActor @Observable
final class LoginItem {
    static let shared = LoginItem()

    private(set) var isOn = SMAppService.mainApp.status == .enabled

    func set(_ on: Bool) {
        let app = SMAppService.mainApp
        try? on ? app.register() : app.unregister()
        // The user turned it off in System Settings before, and only they can turn it on again there.
        if on, app.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        refresh()
    }

    func refresh() { isOn = SMAppService.mainApp.status == .enabled }
}
#endif
