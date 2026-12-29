import Rules
import SwiftUI

private let neverSent: LocalizedStringResource = "Never photos, places, dates, names or anything that can be traced to you. You can turn it off again, but we can’t find and delete what has been sent."

/// Asked once. Everything that is sent is in the text, so it scrolls if it has to, and the answers stay where they are.
/// They look the same on purpose.
struct QuestionScreen: View {
    let model: DarkroomModel
    private let room = Room.quiet

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Help Dodge get better?").asHeadline()
                    Text(Here.whatIsSent)
                    Text(neverSent)
                    PolicyLink().underline()
                    Dodge(mood: .idle).frame(height: 125).frame(maxWidth: .infinity)
                }
                .font(.reading)
                .padding(.horizontal, 24)
                .padding(.top, 52)
                .padding(.bottom, 12)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            VStack(spacing: 12) {
                Button("No thanks") { Task { await model.allowStatistics(false) } }
                Button("Yes, send them") { Task { await model.allowStatistics(true) } }
            }
            .buttonStyle(BigButton(fill: .white, text: .ink))
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .background { room.floor.ignoresSafeArea() }
        }
        .foregroundStyle(room.text)
        .background(room.wall.ignoresSafeArea())
        .preferredColorScheme(.light)
    }
}

/// Turns the anonymous statistics on and off, and shows everything that is waiting to be sent.
struct StatisticsView: View {
    let model: DarkroomModel
    @State private var isTestBuild = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Send anonymous statistics", isOn: Binding { model.statistics.choice == true } set: { yes in
                        Task { await model.allowStatistics(yes) }
                    })
                }
                Section {
                    Text(Here.whatIsSent)
                    Text(neverSent)
                    PolicyLink()
                }
                Section {
                    ForEach(model.statistics.edits, id: \.edit) { WaitingRow(waiting: $0) }
                    if model.statistics.edits.isEmpty { Text("Nothing is waiting to be sent.") }
                } header: {
                    Text("Waiting to be sent")
                } footer: {
                    if !model.statistics.edits.isEmpty { Text("Sent along with it: \(Here.device), version \(version).") }
                }
                if isTestBuild { SendNowSection(model: model) }
            }
            .navigationTitle("Statistics")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { Button("Done") { dismiss() } }
        }
        .task {
            await model.refresh()
            isTestBuild = await TestBuild.isThisOne()
        }
        #if os(macOS)
        .frame(width: 460, height: 560)
        #endif
    }

    private var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }
}

/// Sends what is waiting without the wait for the weekly report. For testing: it only shows in test builds,
/// and goes away when the app leaves TestFlight (LATE-72).
private struct SendNowSection: View {
    private enum Sending { case no, going, sent, failed }

    let model: DarkroomModel
    @State private var sending = Sending.no

    var body: some View {
        if !model.statistics.edits.isEmpty || sending == .sent {
            Section {
                if model.statistics.edits.isEmpty {
                    Text("Sent.", tableName: "OneMoreRound")
                } else if StatisticsMail.toUs == nil {
                    Text("A build from Xcode never sends anything.", tableName: "OneMoreRound")
                } else {
                    Button { Task { await send() } } label: { Text("Send now", tableName: "OneMoreRound") }
                        .disabled(sending == .going)
                    if sending == .failed { Text("It didn’t get through. Try again later.", tableName: "OneMoreRound") }
                }
            }
        }
    }

    private func send() async {
        sending = .going
        sending = await model.sendStatisticsNow() ? .sent : .failed
    }
}

private struct PolicyLink: View {
    var body: some View {
        if let policy = URL(string: String(localized: "https://latedeveloper.dk/privacy/")) { Link("Privacy policy", destination: policy) }
    }
}

private struct WaitingRow: View {
    let waiting: Statistics.Count

    private var edit: Edit { waiting.edit }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            (waiting.count == 1 ? Text("1 photo") : Text("\(waiting.count) photos")).font(.headline)
            Text("Style: \(style). Light: \(light). Colours: \(colour). Crop: \(crop).")
            Text("\(series). \(kept).")
        }
        .accessibilityElement(children: .combine)
    }

    private var style: String {
        switch edit.style {
        case "muted": String(localized: "muted")
        case "vivid": String(localized: "vivid")
        case "warm": String(localized: "warm")
        case "cool": String(localized: "cool")
        case "mono": String(localized: "black and white")
        default: edit.style
        }
    }

    private var light: String {
        switch edit.light {
        case .darker: String(localized: "darker")
        case .little: little
        case .some: some
        case .much: much
        }
    }

    private var colour: String {
        switch edit.colour {
        case .little: little
        case .some: some
        case .much: much
        }
    }

    private var crop: String {
        switch edit.crop {
        case .none: String(localized: "none")
        case .little: little
        case .much: much
        case .undone: String(localized: "undone")
        }
    }

    private var series: String { edit.series ? String(localized: "Part of a series") : String(localized: "One photo") }
    private var kept: String { edit.kept ? String(localized: "Kept") : String(localized: "Binned") }

    private var little: String { String(localized: "little change") }
    private var some: String { String(localized: "some change") }
    private var much: String { String(localized: "much change") }
}
