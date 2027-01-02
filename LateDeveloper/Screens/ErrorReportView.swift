import Rules
import SwiftUI

extension ErrorReport {
    /// What went wrong in a run, or nil if nothing did. Leaves out all else the log knows, such as the name of a headset.
    @MainActor init?(_ entry: WakeEntry) {
        guard let problem = entry.problem else { return nil }
        let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        self.init(
            problem, platform: Here.platform, model: Phone.current.model, system: entry.endState.system ?? "unknown",
            app: name.flatMap(StatisticsMail.version) ?? "0.0", build: entry.build ?? "0"
        )
    }
}

/// Shows all of an error, and sends it to the developer if the user presses the button. Never by itself.
struct ErrorReportView: View {
    private enum Sending { case no, going, failed }

    let entry: WakeEntry
    /// Nil if this version of the app can't send it.
    var mail = StatisticsMail.errors
    @State private var sending = Sending.no
    /// The last one that was sent, so nobody has to wonder whether they did.
    @AppStorage("sentError") private var sentID = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("This helps the developer find out what went wrong. Everything that is sent is below: only this error, not the rest of the log.")
                    Text("Never photos, places or names. It’s deleted after 90 days at most. Until then we can’t find and delete yours, because we don’t know which one it is.")
                    PolicyLink()
                }
                if let report = ErrorReport(entry) {
                    Section {
                        Text(verbatim: report.text).font(.footnote.monospaced()).textSelection(.enabled)
                    } header: {
                        Text("What went wrong")
                    }
                    Section {
                        LabeledContent("Device") { Text(verbatim: "\(Here.device), \(report.model)") }
                        LabeledContent("System") { Text(verbatim: report.system) }
                        LabeledContent("The app") { Text(verbatim: "\(report.app) (\(report.build))") }
                    } header: {
                        Text("Sent along with it")
                    }
                }
            }
            // Always in view, because the error can be longer than the screen.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let report = ErrorReport(entry) {
                    VStack(spacing: 8) { button(report) }
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(.bar)
                }
            }
            .navigationTitle("Send the error")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { Button("Done") { dismiss() } }
        }
        #if os(macOS)
        .frame(width: 460, height: 560)
        #endif
    }

    @ViewBuilder private func button(_ report: ErrorReport) -> some View {
        if sentID == entry.id.uuidString {
            Text("Sent. Thanks for the help.")
        } else if let mail {
            Button { Task { await send(report, by: mail) } } label: { Text("Send to the developer").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(sending == .going)
            if sending == .failed { Text("It didn’t get through. Try again later.") }
        } else {
            Text("This version of the app can’t send it.")
        }
    }

    private func send(_ report: ErrorReport, by mail: StatisticsMail) async {
        sending = .going
        if await mail.send(report) {
            sentID = entry.id.uuidString
            sending = .no
        } else {
            sending = .failed
        }
    }
}
