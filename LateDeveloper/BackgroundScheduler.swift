#if os(iOS)
import BackgroundTasks
import Observation

/// Asks iOS for background time, and hands the time we get to the recorder.
@MainActor @Observable
final class BackgroundScheduler {
    static let shared = BackgroundScheduler()

    static let processingID = "dk.latedeveloper.app.processing"
    static let refreshID = "dk.latedeveloper.app.refresh"

    private(set) var pending: Set<String> = []
    private(set) var submitError: String?

    /// Must be called before the app has finished launching.
    func register() {
        register(Self.processingID, source: .processing, limit: 30 * 60)   // iOS stops it after about five
        register(Self.refreshID, source: .refresh, limit: 20)
    }

    /// Submitting again replaces a waiting request, so only ask for what is missing.
    func submitMissing() async {
        await updatePending()
        if !pending.contains(Self.processingID) { await submit(Self.processingID) }
        if !pending.contains(Self.refreshID) { await submit(Self.refreshID) }
        await updatePending()
    }

    private func updatePending() async {
        pending = Set(await BGTaskScheduler.shared.pendingTaskRequests().map(\.identifier))
    }

    private func submit(_ identifier: String) async {
        let request: BGTaskRequest
        if identifier == Self.processingID {
            let processing = BGProcessingTaskRequest(identifier: identifier)
            processing.requiresExternalPower = true
            processing.requiresNetworkConnectivity = false
            request = processing
        } else {
            request = BGAppRefreshTaskRequest(identifier: identifier)
        }
        do {
            try await BGTaskScheduler.shared.submitTaskRequest(request)
            submitError = nil
        } catch {
            submitError = error.localizedDescription
        }
    }

    private func register(_ identifier: String, source: WakeSource, limit: TimeInterval) {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: .main) { task in
            MainActor.assumeIsolated {
                let work = Task { @MainActor in
                    // Queue the next one first, in case this run is killed.
                    await self.submit(identifier)
                    let outcome = await WakeRecorder().run(source: source, limit: limit) { tally in
                        await FaceToolTrial.shared.continueInBackground(source == .processing ? .processing : .refresh)
                        await workInDarkroomOnPower(tally)
                    }
                    task.setTaskCompleted(success: outcome != .expired)
                }
                task.expirationHandler = { work.cancel() }
            }
        }
    }
}
#endif
