import Foundation
import Security
import StoreKit

enum TestBuild {
    /// True for a build from Xcode or TestFlight, and never for one from the App Store. The same build goes to both,
    /// so this can only be seen when the app runs. In doubt the answer is no.
    static func isThisOne() async -> Bool {
        #if DEBUG
        return await RootView.isRealThing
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
