import SwiftUI

struct LogView: View {
    let log: WakeLog
    let scheduler: BackgroundScheduler
    @Environment(\.dismiss) private var dismiss
    @State private var isCopied = false
    @State private var problem: WakeEntry?

    var body: some View {
        NavigationStack {
            List {
                warnings
                newestProblem
                summary
                runs
            }
            .navigationTitle("Late Developer")
            .sheet(item: $problem) { ErrorReportView(entry: $0) }
            .toolbar {
                let phone = Phone.current
                let file = LogFile(phone: phone, csv: CSV.export(log.entries, from: phone))
                ShareLink(item: file, preview: SharePreview(file.name))
                    .disabled(log.entries.isEmpty)
                #if os(macOS)
                // Not every app under Share takes the log, and it can't be saved as a file, because the app may not write any.
                Button(isCopied ? "Copied" : "Copy the log") {
                    NSPasteboard.general.clearContents()
                    isCopied = NSPasteboard.general.setString(file.csv, forType: .string)
                }
                .disabled(log.entries.isEmpty)
                Button("Done") { dismiss() }
                #endif
            }
        }
        #if os(macOS)
        .frame(width: 480, height: 560)
        #endif
    }

    @ViewBuilder private var warnings: some View {
        #if os(iOS)
        let system = [
            UIApplication.shared.backgroundRefreshStatus == .available
                ? nil : String(localized: "Background App Refresh is off, so iOS will never wake the app. Turn it on in Settings."),
            ProcessInfo.processInfo.isLowPowerModeEnabled
                ? String(localized: "Low Power Mode is on, which holds back background work.") : nil,
            scheduler.submitError.map { String(localized: "iOS refused the request for background time: \($0)") },
        ]
        #else
        let system: [String?] = []
        #endif
        let problems = (system + [log.writeError.map { String(localized: "The log could not be saved: \($0)") }]).compactMap { $0 }
        if !problems.isEmpty {
            Section {
                ForEach(problems, id: \.self) { Label($0, systemImage: "exclamationmark.triangle") }
            }
        }
    }

    @ViewBuilder private var newestProblem: some View {
        if let newest = log.newestProblem {
            Section {
                Button("Send the newest error to the developer") { problem = newest }
            } footer: {
                Text("From \(newest.lastBeat.formatted(date: .abbreviated, time: .shortened)). You see all of it before it’s sent.")
            }
        }
    }

    private var summary: some View {
        let summary = Summary(log.entries, now: .now)
        return Section {
            LabeledContent("Days with 10+ minutes", value: String(localized: "\(summary.goodDays) of \(summary.days)"))
            LabeledContent("Longest run", value: summary.longest.short)
            #if os(iOS)
            LabeledContent("On CarPlay", value: summary.secondsInCar.short)
            LabeledContent("Everywhere else", value: summary.secondsElsewhere.short)
            ForEach([WakeSource.processing, .refresh], id: \.self) { source in
                LabeledContent("Via \(source.label.lowercased())",
                               value: (summary.secondsBySource[source] ?? 0).short)
            }
            #else
            LabeledContent("In all", value: summary.secondsElsewhere.short)
            #endif
        } header: {
            Text("So far")
        } footer: {
            #if os(iOS)
            Text(scheduler.pending.contains(BackgroundScheduler.processingID)
                 ? "Waiting for iOS to find a quiet moment on the charger."
                 : "No background request is waiting.")
            #else
            Text(scheduler.isRunning ? "He’s at it now." : "He looks in about every half hour, when the Mac is on power.")
            #endif
        }
    }

    private var runs: some View {
        Section {
            if log.entries.isEmpty {
                Text("Nothing yet. Leave it on power and go and do something else.")
            }
            ForEach(log.entries) { WakeRow(entry: $0) }
        } header: {
            Text("Log")
        } footer: {
            #if os(iOS)
            Text("Don't swipe the app away in the app switcher. iOS stops waking it if you do.")
            #endif
        }
    }
}

private struct WakeRow: View {
    let entry: WakeEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(entry.source.label, systemImage: entry.source.symbol)
                Spacer()
                if entry.outcome != .marker { Text(entry.activeSeconds.short).monospacedDigit() }
            }
            Group {
                Text(entry.start.formatted(date: .abbreviated, time: .shortened))
                Text(facts.joined(separator: " · "))
                if let detail = entry.detail { Text(detail) }
            }
            .font(.footnote)
        }
        .accessibilityElement(children: .combine)
    }

    private var facts: [String] {
        let state = entry.startState
        return [
            entry.outcome.label,
            entry.wasInCar ? "CarPlay" : nil,
            state.locked ? String(localized: "locked") : String(localized: "unlocked"),
            state.batteryLevel.map { "\(Int(($0 * 100).rounded()))%" },
            state.onPower ? String(localized: "on power") : String(localized: "on battery"),
            heat(entry.endState.thermal),
            entry.work.map { String(localized: "looked at \($0.looked), developed \($0.developed)") },
            entry.longestFreeze > 0 ? String(localized: "frozen up to \(entry.longestFreeze.short)") : nil,
        ].compactMap { $0 }
    }

    /// The log itself keeps the names in English, so that logs can be compared.
    private func heat(_ name: String) -> String? {
        switch name {
        case "nominal": nil
        case "fair": String(localized: "heat: fair")
        case "serious": String(localized: "heat: serious")
        case "critical": String(localized: "heat: critical")
        default: String(localized: "heat: unknown")
        }
    }
}

private extension WakeSource {
    var label: String {
        switch self {
        case .processing: String(localized: "Background task")
        case .refresh: String(localized: "Background refresh")
        case .shortcut: String(localized: "Charger automation")
        case .mac: String(localized: "On the Mac")
        case .open: String(localized: "While the app was open")
        case .unplugged: String(localized: "Unplugged")
        }
    }

    var symbol: String {
        switch self {
        case .processing: "moon.zzz"
        case .refresh: "arrow.clockwise"
        case .shortcut: "bolt.fill"
        case .mac: "desktopcomputer"
        case .open: "macwindow"
        case .unplugged: "bolt.slash"
        }
    }
}

private extension WakeOutcome {
    var label: String? {
        switch self {
        case .running: String(localized: "running now")
        case .finished: String(localized: "finished")
        case .unplugged: String(localized: "stopped when unplugged")
        case .expired: String(localized: "stopped by the system")
        case .killed: String(localized: "ended without warning")
        case .failed: String(localized: "never started")
        case .marker: nil
        }
    }
}

private extension TimeInterval {
    var short: String {
        Duration.seconds(self).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .narrow, maximumUnitCount: 2))
    }
}

#if DEBUG
#Preview {
    LogView(log: .sample, scheduler: .shared)
}
#endif
