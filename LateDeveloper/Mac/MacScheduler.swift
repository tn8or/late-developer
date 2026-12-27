#if os(macOS)
import Foundation
import Observation

/// The Mac's side of BackgroundScheduler. The app stays open, so it only asks macOS for a good moment.
@MainActor @Observable
final class BackgroundScheduler {
    static let shared = BackgroundScheduler()

    private(set) var isRunning = false

    /// Far more than a full library should need. A run ends when there is nothing left to do.
    private static let limit: TimeInterval = 6 * 60 * 60

    @ObservationIgnored private let activity = NSBackgroundActivityScheduler(identifier: "dk.latedeveloper.app.developing")

    /// Once right away, and then about every half hour.
    func start() {
        activity.repeats = true
        activity.interval = 30 * 60
        activity.tolerance = 10 * 60
        activity.qualityOfService = .utility
        activity.schedule { completion in
            Task { @MainActor in
                // The Mac may be needed for something else. macOS only answers that during a run it started, and throws otherwise.
                let outcome = await self.developIfAllowed { self.activity.shouldDefer }
                completion(outcome == .expired ? .deferred : .finished)
            }
        }
        Task { await developIfAllowed() }
    }

    @discardableResult
    private func developIfAllowed(shouldStop: @escaping @MainActor () -> Bool = { false }) async -> WakeOutcome? {
        guard ApplePhotos.isAllowed else { return nil }
        return await run(recorder: WakeRecorder(), work: workInDarkroom, shouldStop: shouldStop)
    }

    /// Nil if this isn't the time for it.
    func run(recorder: WakeRecorder, work: @escaping @Sendable (WorkTally) async -> Void,
             shouldStop: @escaping @MainActor () -> Bool = { false }) async -> WakeOutcome? {
        guard !isRunning, recorder.state().onPower else { return nil }
        isRunning = true
        defer { isRunning = false }
        // Without this macOS slows down an app that has no window. The Mac may still go to sleep.
        let token = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Developing photos")
        defer { ProcessInfo.processInfo.endActivity(token) }

        let working = Task {
            await recorder.run(source: .mac, limit: Self.limit, work: work) { _ in
                Task { await DarkroomModel.shared.refresh() }
                if shouldStop() { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        let outcome = await working.value
        await DarkroomModel.shared.refresh()
        return outcome
    }
}
#endif
