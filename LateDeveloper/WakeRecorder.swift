import Foundation

/// Stays alive for as long as it is allowed to, and writes a heartbeat to the log on the way.
@MainActor
struct WakeRecorder {
    var log: WakeLog = .shared
    var interval: TimeInterval = 10
    var state: @MainActor () -> PhoneState = { .current() }

    /// Runs until `limit`, until the charger is removed, or until the surrounding task is cancelled.
    /// `work` runs alongside and is cancelled when the time is up. This is the one place that decides how background time is spent.
    @discardableResult
    func run(id: UUID = UUID(), source: WakeSource, limit: TimeInterval,
             work: @escaping @Sendable () async -> Void = {},
             onBeat: @MainActor (TimeInterval) -> Void = { _ in }) async -> WakeOutcome {
        let working = Task(priority: .utility, operation: work)
        defer { working.cancel() }
        var entry = WakeEntry(id: id, source: source, start: .now, state: state())
        log.save(entry)

        while entry.outcome == .running {
            let elapsed = Date.now.timeIntervalSince(entry.start)
            let pause = min(interval, max(0, limit - elapsed))
            let cancelled = (try? await Task.sleep(for: .seconds(pause))) == nil
            entry.beat(at: .now, state: state(), interval: interval)

            if cancelled {
                entry.outcome = .expired
            } else if entry.chargerWasRemoved {
                entry.outcome = .unplugged
            } else if entry.lastBeat.timeIntervalSince(entry.start) >= limit {
                entry.outcome = .finished
            }
            // Keep a reason that was added from outside while we slept.
            entry.detail = log.entry(id)?.detail
            log.save(entry)
            onBeat(entry.lastBeat.timeIntervalSince(entry.start))
        }
        return entry.outcome
    }

    func mark(_ source: WakeSource) {
        log.save(WakeEntry(source: source, start: .now, state: state(), outcome: .marker))
    }

    /// Adds why a run stopped. A run that never got going is logged as failed.
    func explain(_ id: UUID, source: WakeSource, reason: String) {
        if var entry = log.entry(id) {
            entry.detail = reason
            log.save(entry)
        } else {
            log.save(WakeEntry(id: id, source: source, start: .now, state: state(),
                               outcome: .failed, detail: reason))
        }
    }
}

/// Develops photos, if the user has let the app see them.
@Sendable func workInDarkroom() async {
    guard ApplePhotos.isAllowed else { return }
    await Darkroom.shared?.work()
}
