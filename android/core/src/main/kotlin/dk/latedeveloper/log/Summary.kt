package dk.latedeveloper.log

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit

/** The answers to the questions the test asks: is there enough time, and does the graphics chip work? */
data class Summary(
    /** Days from the first entry to now, both included. */
    val days: Int = 0,
    /** Days with at least ten minutes of running. */
    val goodDays: Int = 0,
    val longestMillis: Long = 0,
    val inCarMillis: Long = 0,
    val elsewhereMillis: Long = 0,
    /** Checks that found the phone on power, and how many of those found no run going on. */
    val checksOnPower: Int = 0,
    val checksOnPowerWithoutRun: Int = 0,
    val gpuTests: Int = 0,
    val gpuFailures: Int = 0,
) {
    companion object {
        const val GOOD_DAY_MILLIS = 10 * 60 * 1000L

        fun of(entries: List<WakeEntry>, now: Long, zone: ZoneId = ZoneId.systemDefault()): Summary {
            val first = entries.minOfOrNull { it.start } ?: return Summary()
            fun day(millis: Long): LocalDate = Instant.ofEpochMilli(millis).atZone(zone).toLocalDate()

            val runs = entries.filter { it.outcome != WakeOutcome.MARKER }
            val (inCar, elsewhere) = runs.partition { it.wasInCar }
            val onPower = entries.filter { it.outcome == WakeOutcome.MARKER && it.startState.onPower }
            return Summary(
                days = maxOf(0, ChronoUnit.DAYS.between(day(first), day(now)).toInt()) + 1,
                goodDays = runs.groupBy { day(it.start) }.values
                    .count { run -> run.sumOf { it.activeMillis } >= GOOD_DAY_MILLIS },
                longestMillis = runs.maxOfOrNull { it.activeMillis } ?: 0,
                inCarMillis = inCar.sumOf { it.activeMillis },
                elsewhereMillis = elsewhere.sumOf { it.activeMillis },
                checksOnPower = onPower.size,
                checksOnPowerWithoutRun = onPower.count { check ->
                    runs.none { it.outcome == WakeOutcome.RUNNING && it.start <= check.start || check.start in it.start..it.lastBeat }
                },
                gpuTests = runs.sumOf { it.gpu.tests },
                gpuFailures = runs.sumOf { it.gpu.failures },
            )
        }
    }
}
