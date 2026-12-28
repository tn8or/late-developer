import StoreKit
import SwiftUI

/// Starts a round right away, also on battery and when enough is waiting. For testing: it only shows in test builds,
/// and goes away when the app leaves TestFlight (LATE-72).
struct OneMoreRoundButton: View {
    let model: DarkroomModel
    @State private var isTestBuild = false

    var body: some View {
        // A stack, because an empty group never starts its task.
        ZStack {
            if isTestBuild, isInTheDarkroom {
                Button { Task { await model.oneMoreRound() } } label: {
                    HStack(spacing: 8) {
                        if isRunning { ProgressView().controlSize(.small) }
                        label.font(.label).multilineTextAlignment(.leading)
                    }
                    .frame(minHeight: 48)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .disabled(isRunning)
                .foregroundStyle(model.screen == .working ? Room.darkroom.text : .ink)
                .padding(.leading, 24)
                .padding(.trailing, 72)   // room for the button in the other corner
            }
        }
        .task { isTestBuild = await TestBuild.isThisOne() }
        .task(id: model.round) {
            guard model.round?.isOver == true, (try? await Task.sleep(for: .seconds(10))) != nil else { return }
            model.forgetRound()
        }
    }

    private var isRunning: Bool { model.round?.isOver == false }

    private var isInTheDarkroom: Bool {
        switch model.screen {
        case .working, .nothing, .drying, .found: true
        default: false
        }
    }

    private var label: Text {
        switch model.round {
        case nil: Text("One more round", tableName: "OneMoreRound")
        case .looking, .developing: Text("He’s at it…", tableName: "OneMoreRound")
        case .found: Text("Found a new one", tableName: "OneMoreRound")
        case .nothing: Text("Found nothing new", tableName: "OneMoreRound")
        case .notReady: Text("Couldn’t fetch the photo", tableName: "OneMoreRound")
        case .stopped: Text("Didn’t get to the end", tableName: "OneMoreRound")
        }
    }
}

enum TestBuild {
    /// True for a build from Xcode or TestFlight, and never for one from the App Store. The same build goes to both,
    /// so this can only be seen when the app runs. In doubt the answer is no.
    static func isThisOne() async -> Bool {
        #if DEBUG
        // Made-up photos are for screenshots, which only show the button when asked to.
        return await RootView.isRealThing || ProcessInfo.processInfo.arguments.contains("-oneMoreRound")
        #elseif os(macOS)
        return await isSignedForTestFlight()
        #else
        if Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt" { return true }
        let app = try? await AppTransaction.shared
        return (try? app?.payloadValue)?.environment == .sandbox
        #endif
    }

    #if os(macOS)
    /// AppTransaction is known to fail for Mac apps from TestFlight. The certificate that Apple signs those with has a mark of its own.
    @concurrent static func isSignedForTestFlight() async -> Bool {
        var code: SecStaticCode?
        var mark: SecRequirement?
        guard SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString("anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.25.1]" as CFString, [], &mark) == errSecSuccess,
              let mark
        else { return false }
        return SecStaticCodeCheckValidity(code, [], mark) == errSecSuccess
    }
    #endif
}
