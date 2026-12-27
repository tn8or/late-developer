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
            Task { @MainActor in completion(await self.run() == .expired ? .deferred : .finished) }
        }
        Task { await run() }
    }

    /// Nil if this isn't the time for it.
    @discardableResult
    private func run() async -> WakeOutcome? {
        guard !isRunning, ApplePhotos.isAllowed, PhoneState.current().onPower else { return nil }
        isRunning = true
        defer { isRunning = false }
        // Without this macOS slows down an app that has no window. The Mac may still go to sleep.
        let token = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Developing photos")
        defer { ProcessInfo.processInfo.endActivity(token) }

        let work = Task {
            await WakeRecorder().run(source: .mac, limit: Self.limit, work: workInDarkroom) { _ in
                Task { await DarkroomModel.shared.refresh() }
                // The Mac is needed for something else.
                if self.activity.shouldDefer { withUnsafeCurrentTask { $0?.cancel() } }
            }
        }
        let outcome = await work.value
        await DarkroomModel.shared.refresh()
        return outcome
    }
}
#endif
