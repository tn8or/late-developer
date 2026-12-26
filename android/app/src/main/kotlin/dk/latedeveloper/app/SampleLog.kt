package dk.latedeveloper.app

import dk.latedeveloper.log.GpuTally
import dk.latedeveloper.log.PhoneState
import dk.latedeveloper.log.WakeEntry
import dk.latedeveloper.log.WakeOutcome
import dk.latedeveloper.log.WakeSource

/** Made-up entries for screenshots. Debug builds show them when started with --ez sampleLog true. */
fun sampleLog(now: Long = System.currentTimeMillis()): List<WakeEntry> {
    val minute = 60_000L
    val desk = PhoneState(
        batteryLevel = 0.62, onPower = true, locked = true, screenOn = false, thermal = "none",
        lowPowerMode = false, audioOutput = "", inCar = false, standbyBucket = "working set")
    val car = desk.copy(locked = false, screenOn = true, thermal = "light", inCar = true)

    fun entry(minutesAgo: Long, minutes: Long, state: PhoneState, outcome: WakeOutcome, detail: String? = null): WakeEntry {
        val start = now - minutesAgo * minute
        return WakeEntry(id = "sample-$minutesAgo", source = WakeSource.CHARGING, start = start, startState = state)
            .beat(start + minutes * minute, state, interval = 60 * minute)
            .copy(outcome = outcome, detail = detail, gpu = GpuTally(minutes.toInt(), 0, 48, "Sample chip"))
    }
    return listOf(
        entry(180, 1, desk, WakeOutcome.KILLED, "low memory"),
        WakeEntry("sample-check", WakeSource.CHECK, now - 900 * minute, outcome = WakeOutcome.MARKER, startState = desk),
        entry(1500, 26, car, WakeOutcome.UNPLUGGED),
        entry(1531, 30, car, WakeOutcome.FINISHED),
        entry(2900, 12, desk, WakeOutcome.EXPIRED, "device state, such as heat"),
    )
}
