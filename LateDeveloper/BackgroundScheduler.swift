#if os(iOS)
import BackgroundTasks
import Observation

/// Asks iOS for background time, and hands the time we get to the recorder.
@MainActor @Observable
final class BackgroundScheduler {
    static let shared = BackgroundScheduler()

    static let processingID = "dk.latedeveloper.app.processing"
    /// Earlier versions also asked for short rounds. iOS may still have one waiting, and stops an app that doesn't answer it.
    private static let refreshID = "dk.latedeveloper.app.refresh"

    private(set) var pending: Set<String> = []
    private(set) var submitError: String?

    /// Must be called before the app has finished launching.
    func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.refreshID, using: .main) { $0.setTaskCompleted(success: true) }
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.processingID, using: .main) { task in
            MainActor.assumeIsolated {
                let work = Task { @MainActor in
                    // Queue the next one first, in case this run is killed.
                    await self.submit()
                    // iOS stops it after about five minutes.
                    let outcome = await WakeRecorder().run(source: .processing, limit: 30 * 60) { tally in
                        await workInDarkroomOnPower(tally)
                    }
                    let pause = Self.pause(after: outcome, isHeldUp: await Darkroom.shared?.isHeldUp ?? false)
                    // Without the charger he did nothing, and the next charge is the one that counts.
                    if pause > 0, PhoneState.current().onPower { await self.submit(after: pause) }
                    task.setTaskCompleted(success: outcome != .expired)
                }
                task.expirationHandler = { work.cancel() }
            }
        }
    }

    /// How long to leave the phone alone. He should wake a couple of times a day, but not miss a charge when there is more to do.
    static func pause(after outcome: WakeOutcome, isHeldUp: Bool) -> TimeInterval {
        guard outcome == .finished else { return 0 }
        return isHeldUp ? 2 * 3_600 : 8 * 3_600
    }

    /// Submitting again replaces a waiting request, so only ask for what is missing.
    func submitMissing() async {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshID)
        await updatePending()
        if !pending.contains(Self.processingID) { await submit() }
        await updatePending()
    }

    private func updatePending() async {
        pending = Set(await BGTaskScheduler.shared.pendingTaskRequests().map(\.identifier))
    }

    private func submit(after pause: TimeInterval = 0) async {
        let request = BGProcessingTaskRequest(identifier: Self.processingID)
        request.requiresExternalPower = true
        request.requiresNetworkConnectivity = false
        if pause > 0 { request.earliestBeginDate = .now + pause }
        do {
            try await BGTaskScheduler.shared.submitTaskRequest(request)
            submitError = nil
        } catch {
            submitError = error.localizedDescription
        }
    }
}
#endif
