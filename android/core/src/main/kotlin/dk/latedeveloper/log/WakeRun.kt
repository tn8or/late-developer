package dk.latedeveloper.log

import java.util.UUID
import kotlinx.coroutines.delay

/**
 * One run in the background. Stays alive for as long as it is allowed to, and writes a heartbeat
 * to the log on the way. Android stops a run from another thread, hence the locks.
 */
class WakeRun(
    private val log: WakeLog,
    source: WakeSource,
    private val limit: Long,
    private val interval: Long = 10_000,
    private val clock: () -> Long = System::currentTimeMillis,
    private val state: () -> PhoneState,
) {
    var entry = WakeEntry(id = UUID.randomUUID().toString(), source = source, start = clock(), startState = state())
        private set

    init {
        log.save(entry)
    }

    /** Returns when the run has reached [limit], the charger is removed, or [stop] was called. */
    suspend fun keepAlive(): WakeOutcome {
        while (entry.outcome == WakeOutcome.RUNNING) {
            delay(minOf(interval, maxOf(0, entry.start + limit - clock())))
            beat()
        }
        return entry.outcome
    }

    @Synchronized
    fun beat() {
        if (entry.outcome != WakeOutcome.RUNNING) return
        val next = entry.beat(clock(), state(), interval)
        save(next.copy(outcome = when {
            next.chargerWasRemoved -> WakeOutcome.UNPLUGGED
            next.lastBeat - next.start >= limit -> WakeOutcome.FINISHED
            else -> WakeOutcome.RUNNING
        }))
    }

    /** Android wants the run to end. [noLongerCharging] is the reason it gave, which it can also give with the charger in. */
    @Synchronized
    fun stop(reason: String, noLongerCharging: Boolean) {
        if (entry.outcome != WakeOutcome.RUNNING) return
        val last = entry.beat(clock(), state(), interval)
        val unplugged = noLongerCharging && !last.endState.onPower
        save(last.copy(outcome = if (unplugged) WakeOutcome.UNPLUGGED else WakeOutcome.EXPIRED,
            detail = if (unplugged) null else reason))
    }

    /** A result that arrives after the run has ended still counts. */
    @Synchronized
    fun add(result: GpuResult) = save(entry.copy(gpu = entry.gpu + result))

    /** Kept until the next heartbeat, so a run through a large library doesn't write a file for every photo. */
    @Synchronized
    fun note(step: (PhotoTally) -> PhotoTally) {
        entry = entry.copy(photos = step(entry.photos))
    }

    private fun save(next: WakeEntry) {
        entry = next
        log.save(next)
    }
}
