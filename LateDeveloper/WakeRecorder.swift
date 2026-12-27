import Foundation

/// Stays alive for as long as it is allowed to, and writes a heartbeat to the log on the way.
@MainActor
struct WakeRecorder {
    var log: WakeLog = .shared
    var interval: TimeInterval = 10
    var state: @MainActor () -> PhoneState = { .current() }

    /// Runs until `limit`, until the photos are done, until the charger is removed, or until the surrounding task is cancelled.
    /// `work` runs alongside and is cancelled when the time is up. This is the one place that decides how background time is spent.
    @discardableResult
    func run(id: UUID = UUID(), source: WakeSource, limit: TimeInterval,
             work: @escaping @Sendable (WorkTally) async -> Void = { _ in },
             onBeat: @MainActor (TimeInterval) -> Void = { _ in }) async -> WakeOutcome {
        let tally = WorkTally()
        let working = Task(priority: .utility) {
            await work(tally)
            tally.finish()
        }
        defer { working.cancel() }
        var entry = WakeEntry(id: id, source: source, start: .now, state: state())
        log.save(entry)

        while entry.outcome == .running {
            let elapsed = Date.now.timeIntervalSince(entry.start)
            let pause = min(interval, max(0, limit - elapsed))
            let wasWorking = !tally.isFinished
            let cancelled = (try? await Task.sleep(for: .seconds(pause))) == nil
            entry.beat(at: .now, state: state(), interval: interval)
            let workedBefore = entry.work?.activeSeconds ?? 0
            entry.work = tally.work
            entry.work?.activeSeconds = wasWorking ? entry.activeSeconds : workedBefore

            if cancelled {
                entry.outcome = .expired
            } else if entry.chargerWasRemoved {
                entry.outcome = .unplugged
            } else if entry.work != nil, tally.isFinished {
                entry.outcome = .finished   // no photos left to develop, so hand back the time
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

/// Counts what a run gets done, for the log.
@MainActor
final class WorkTally {
    private(set) var work: PhotoWork?
    private(set) var isFinished = false

    func start() { work = PhotoWork() }
    func finish() { isFinished = true }

    func add(_ step: Darkroom.Step) {
        switch step {
        case .looked(let count): work?.looked += count
        case .developed, .saved: work?.developed += 1
        case .planned, .idle: break
        }
    }
}

/// The short refresh also comes when the phone runs on its battery, and photos wait for the charger.
@Sendable func workInDarkroomOnPower(_ tally: WorkTally) async {
    if await PhoneState.current().onPower { await workInDarkroom(tally) }
}

/// Develops photos, if the user has let the app see them.
@Sendable func workInDarkroom(_ tally: WorkTally) async {
    guard ApplePhotos.isAllowed, let darkroom = Darkroom.shared else { return }
    await tally.start()
    async let sending: Void = darkroom.sendStatistics()
    await darkroom.work { step in
        await tally.add(step)
        if step == .developed || step == .idle { await Teller.shared.tell(from: darkroom) }
    }
    await sending
}
