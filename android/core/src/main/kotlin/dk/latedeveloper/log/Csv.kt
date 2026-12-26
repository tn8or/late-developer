package dk.latedeveloper.log

import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import kotlin.math.roundToInt

/** The columns up to "detail" are the same as in the iOS app's export, with "android" where it has "ios". */
object Csv {
    private val header = listOf(
        "model", "android", "start", "last_seen", "source", "outcome", "active_seconds", "longest_freeze_seconds",
        "in_car", "battery_start", "battery_end", "power_start", "power_end",
        "locked_start", "locked_end", "thermal_start", "thermal_end",
        "low_power_mode", "audio_start", "audio_end", "detail",
        "screen_on_start", "screen_on_end", "standby_bucket",
        "gpu_tests", "gpu_failures", "gpu_slowest_ms", "gpu_chip", "gpu_error",
        "photos_looked", "photos_developed", "photos_error",
    )

    fun export(entries: List<WakeEntry>, model: String, zone: ZoneId = ZoneId.systemDefault()): String {
        fun date(millis: Long) = DateTimeFormatter.ISO_OFFSET_DATE_TIME
            .format(Instant.ofEpochMilli(millis).truncatedTo(ChronoUnit.SECONDS).atZone(zone))

        val rows = entries.sortedBy { it.start }.map { e ->
            listOf(
                model, e.startState.system,
                date(e.start), date(e.lastBeat), e.source.name.lowercase(), e.outcome.name.lowercase(),
                e.activeMillis / 1000, e.longestFreezeMillis / 1000,
                e.wasInCar, percent(e.startState.batteryLevel), percent(e.endState.batteryLevel),
                e.startState.onPower, e.endState.onPower,
                e.startState.locked, e.endState.locked, e.startState.thermal, e.endState.thermal,
                e.startState.lowPowerMode, e.startState.audioOutput, e.endState.audioOutput, e.detail,
                e.startState.screenOn, e.endState.screenOn, e.startState.standbyBucket,
                e.gpu.tests, e.gpu.failures, e.gpu.slowestMillis, e.gpu.chip, e.gpu.lastError,
                e.photos.looked, e.photos.developed, e.photos.error,
            ).map { it?.toString().orEmpty() }
        }
        return (listOf(header) + rows).joinToString("") { row -> row.joinToString(",", postfix = "\n", transform = ::quote) }
    }

    private fun percent(level: Double?) = level?.let { (it * 100).roundToInt() }

    private fun quote(field: String) =
        if (field.any { it in ",\"\n\r" }) "\"${field.replace("\"", "\"\"")}\"" else field
}
