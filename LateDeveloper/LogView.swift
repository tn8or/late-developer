import AppIntents
import SwiftUI

struct LogView: View {
    let log: WakeLog
    let scheduler: BackgroundScheduler

    var body: some View {
        NavigationStack {
            List {
                Section { NavigationLink("Photos") { DarkroomView() } }
                warnings
                summary
                setup
                runs
            }
            .navigationTitle("Late Developer")
            .toolbar {
                let phone = Phone.current
                let file = LogFile(phone: phone, csv: CSV.export(log.entries, from: phone))
                ShareLink(item: file, preview: SharePreview(file.name))
                    .disabled(log.entries.isEmpty)
            }
        }
    }

    @ViewBuilder private var warnings: some View {
        let problems = [
            UIApplication.shared.backgroundRefreshStatus == .available
                ? nil : "Background App Refresh is off, so iOS will never wake the app. Turn it on in Settings.",
            ProcessInfo.processInfo.isLowPowerModeEnabled
                ? "Low Power Mode is on, which holds back background work." : nil,
            scheduler.submitError.map { "iOS refused the request for background time: \($0)" },
            log.writeError.map { "The log could not be saved: \($0)" },
        ].compactMap { $0 }
        if !problems.isEmpty {
            Section {
                ForEach(problems, id: \.self) { Label($0, systemImage: "exclamationmark.triangle") }
            }
        }
    }

    private var summary: some View {
        let summary = Summary(log.entries, now: .now)
        return Section {
            LabeledContent("Days with 10+ minutes", value: "\(summary.goodDays) of \(summary.days)")
            LabeledContent("Longest run", value: summary.longest.short)
            LabeledContent("On CarPlay", value: summary.secondsInCar.short)
            LabeledContent("Everywhere else", value: summary.secondsElsewhere.short)
            ForEach([WakeSource.processing, .shortcut, .refresh], id: \.self) { source in
                LabeledContent("Via \(source.label.lowercased())",
                               value: (summary.secondsBySource[source] ?? 0).short)
            }
        } header: {
            Text("So far")
        } footer: {
            Text(scheduler.pending.contains(BackgroundScheduler.processingID)
                 ? "Waiting for iOS to find a quiet moment on the charger."
                 : "No background request is waiting.")
        }
    }

    private var setup: some View {
        Section {
            DisclosureGroup("Set up the charger automations") {
                Text("1. In Shortcuts, open Automation and add Charger.")
                Text("2. Choose Is Connected and Run Immediately, then pick Charger Connected from Late Developer.")
                Text("3. Do the same for Is Disconnected with Charger Disconnected.")
                ShortcutsLink()
            }
        } footer: {
            Text("Don't swipe the app away in the app switcher. iOS stops waking it if you do.")
        }
    }

    private var runs: some View {
        Section("Log") {
            if log.entries.isEmpty {
                Text("Nothing yet. Plug in and go and do something else.").foregroundStyle(.secondary)
            }
            ForEach(log.entries) { WakeRow(entry: $0) }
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
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var facts: [String] {
        let state = entry.startState
        return [
            entry.outcome.label,
            entry.wasInCar ? "CarPlay" : nil,
            state.locked ? "locked" : "unlocked",
            state.batteryLevel.map { "\(Int(($0 * 100).rounded()))%" },
            state.onPower ? "on power" : "on battery",
            entry.endState.thermal == "nominal" ? nil : "heat: \(entry.endState.thermal)",
            entry.work.map { "looked at \($0.looked), developed \($0.developed)" },
            entry.longestFreeze > 0 ? "frozen up to \(entry.longestFreeze.short)" : nil,
        ].compactMap { $0 }
    }
}

private extension WakeSource {
    var label: String {
        switch self {
        case .processing: "Background task"
        case .refresh: "Background refresh"
        case .shortcut: "Charger automation"
        case .unplugged: "Unplugged"
        }
    }

    var symbol: String {
        switch self {
        case .processing: "moon.zzz"
        case .refresh: "arrow.clockwise"
        case .shortcut: "bolt.fill"
        case .unplugged: "bolt.slash"
        }
    }
}

private extension WakeOutcome {
    var label: String? {
        switch self {
        case .running: "running now"
        case .finished: "ran to our own limit"
        case .unplugged: "stopped when unplugged"
        case .expired: "stopped by iOS"
        case .killed: "ended without warning"
        case .failed: "never started"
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
