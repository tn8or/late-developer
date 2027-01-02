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
    func run(source: WakeSource, limit: TimeInterval,
             work: @escaping @Sendable (WorkTally) async -> Void = { _ in },
             onBeat: @MainActor (TimeInterval) -> Void = { _ in }) async -> WakeOutcome {
        let tally = WorkTally()
        let working = Task(priority: .utility) {
            await work(tally)
            tally.finish()
        }
        defer { working.cancel() }
        var entry = WakeEntry(source: source, start: .now, state: state())
        log.save(entry)

        while entry.outcome == .running {
            let elapsed = Date.now.timeIntervalSince(entry.start)
            let pause = min(interval, max(0, limit - elapsed))
            let wasWorking = !tally.isFinished
            // Not the whole pause if he gets done, so he doesn't keep the phone awake for nothing.
            let next = Date.now + pause
            var cancelled = false
            repeat {
                cancelled = (try? await Task.sleep(for: .seconds(min(1, max(0, next.timeIntervalSinceNow))))) == nil
            } while !cancelled && !tally.isFinished && Date.now < next
            entry.beat(at: .now, state: state(), interval: interval)
            let workedBefore = entry.work?.activeSeconds ?? 0
            entry.work = tally.work
            entry.detail = tally.detail
            entry.problem = tally.problem
            entry.work?.activeSeconds = wasWorking ? entry.activeSeconds : workedBefore

            if cancelled {
                entry.outcome = .expired
            } else if entry.chargerWasRemoved {
                entry.outcome = .unplugged
            } else if tally.isFinished {
                entry.outcome = .finished   // nothing more to do, so hand back the time
            } else if entry.lastBeat.timeIntervalSince(entry.start) >= limit {
                entry.outcome = .finished
            }
            log.save(entry)
            onBeat(entry.lastBeat.timeIntervalSince(entry.start))
        }
        return entry.outcome
    }
}

/// Counts what a run gets done, for the log.
@MainActor
final class WorkTally {
    private(set) var work: PhotoWork?
    private(set) var isFinished = false
    /// Why the work ended.
    private(set) var detail: String?
    private(set) var problem: String?

    func start() { work = PhotoWork() }
    func finish() { isFinished = true }
    func explain(_ detail: String, problem: String? = nil) { (self.detail, self.problem) = (detail, problem) }

    func add(_ step: Darkroom.Step) {
        switch step {
        case .looked(let count): work?.looked += count
        case .developed, .saved: work?.developed += 1
        case .planned, .met, .idle: break
        }
    }
}

/// iOS is only asked for time on the charger, but it may have been pulled out since.
@Sendable func workInDarkroomOnPower(_ tally: WorkTally) async {
    if await PhoneState.current().onPower { await workInDarkroom(tally) }
}

/// Develops photos, if the user has let the app see them.
@Sendable func workInDarkroom(_ tally: WorkTally) async {
    guard ApplePhotos.isAllowed, let darkroom = Darkroom.shared else { return }
    await tally.start()
    async let sending: Void = darkroom.sendStatistics()
    await withTaskCancellationHandler {
        let account = await darkroom.work { step in
            await tally.add(step)
            if step == .developed || step == .idle { await Teller.shared.tell(from: darkroom) }
        }
        let slow = await darkroom.slowParts
        await tally.explain(account + (slow.map { "; time went to " + $0 } ?? ""), problem: darkroom.roundProblem)
    } onCancel: {
        Task(priority: .high) { await darkroom.people?.mayBeStopped(true) }
    }
    await sending
}
