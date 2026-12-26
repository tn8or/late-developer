#if os(iOS)
import AppIntents

/// Run by a "Charger is connected" automation. LongRunningIntent lifts the usual 30-second limit,
/// and iOS shows the progress as a Live Activity.
struct ChargerConnectedIntent: LongRunningIntent, CancellableIntent {
    static let title: LocalizedStringResource = "Charger Connected"
    static let description = IntentDescription("Develops photos after you plug in, and logs how long it may run.")

    private static let limit: TimeInterval = 30 * 60

    func perform() async throws -> some IntentResult {
        let id = UUID()
        do {
            try await performBackgroundTask {
                progress.totalUnitCount = Int64(Self.limit)
                progress.localizedDescription = String(localized: "Developing photos")
                await WakeRecorder().run(id: id, source: .shortcut, limit: Self.limit, work: workInDarkroom) { elapsed in
                    progress.completedUnitCount = min(Int64(elapsed), Int64(Self.limit))
                    progress.localizedAdditionalDescription = String(localized: "\(Int(elapsed) / 60) min so far")
                }
            } onCancel: { reason in
                Task { @MainActor in
                    WakeRecorder().explain(id, source: .shortcut, reason: "Stopped by iOS: \(reason)")
                }
            }
        } catch {
            await WakeRecorder().explain(id, source: .shortcut, reason: "Error: \(error)")
        }
        return .result()
    }
}

/// Run by a "Charger is disconnected" automation, so the log shows how long the phone was charging.
struct ChargerDisconnectedIntent: AppIntent {
    static let title: LocalizedStringResource = "Charger Disconnected"
    static let description = IntentDescription("Notes in the log that you unplugged.")

    func perform() async throws -> some IntentResult {
        await WakeRecorder().mark(.unplugged)
        return .result()
    }
}

struct LateDeveloperShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ChargerConnectedIntent(),
                    phrases: ["Charger connected in \(.applicationName)"],
                    shortTitle: "Charger Connected", systemImageName: "bolt.fill")
        AppShortcut(intent: ChargerDisconnectedIntent(),
                    phrases: ["Charger disconnected in \(.applicationName)"],
                    shortTitle: "Charger Disconnected", systemImageName: "bolt.slash")
    }
}
#endif
