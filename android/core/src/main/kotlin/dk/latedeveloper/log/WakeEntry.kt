package dk.latedeveloper.log

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** What got the app running. */
@Serializable
enum class WakeSource {
    /** The job that only needs power. This is the one that matters. */
    @SerialName("charging") CHARGING,

    /** A look at the phone every 15 minutes or so, a marker and not a run. */
    @SerialName("check") CHECK,
}

@Serializable
enum class WakeOutcome {
    @SerialName("running") RUNNING,

    /** Reached our own time limit. */
    @SerialName("finished") FINISHED,

    /** The charger was removed, so we stopped. */
    @SerialName("unplugged") UNPLUGGED,

    /** Android asked us to stop. */
    @SerialName("expired") EXPIRED,

    /** The process vanished without a warning. */
    @SerialName("killed") KILLED,

    @SerialName("marker") MARKER,
}

/** The state of the phone at one moment. */
@Serializable
data class PhoneState(
    /** 0..1, null when unknown. */
    val batteryLevel: Double?,
    val onPower: Boolean,
    val locked: Boolean,
    val screenOn: Boolean,
    val thermal: String,
    val lowPowerMode: Boolean,
    /** For example "bluetooth: Kitchen". */
    val audioOutput: String,
    /** Android Auto, or a car that runs Android itself. */
    val inCar: Boolean,
    /** How much Android thinks the app is used. "restricted" holds jobs back even on power. */
    val standbyBucket: String,
    /** Android's version and build, because an update in the middle of the week can change the rules. */
    val system: String? = null,
)

/** What came of trying the graphics chip while the app was off screen. */
@Serializable
data class GpuTally(
    val tests: Int = 0,
    val failures: Int = 0,
    val slowestMillis: Long = 0,
    val chip: String? = null,
    val lastError: String? = null,
) {
    operator fun plus(result: GpuResult) = GpuTally(
        tests = tests + 1,
        failures = failures + if (result.error == null) 0 else 1,
        slowestMillis = maxOf(slowestMillis, result.millis),
        chip = result.chip ?: chip,
        lastError = result.error ?: lastError,
    )
}

/** What the darkroom got done in a run. All zero for a run that only kept the app alive. */
@Serializable
data class PhotoTally(val looked: Int = 0, val developed: Int = 0, val error: String? = null)

/** One try. It worked if there is no error. */
data class GpuResult(val millis: Long, val chip: String?, val error: String? = null)

/** One time the app was woken, updated while it runs. Times are milliseconds since 1970. */
@Serializable
data class WakeEntry(
    val id: String,
    val source: WakeSource,
    val start: Long,
    val lastBeat: Long = start,
    val outcome: WakeOutcome = WakeOutcome.RUNNING,
    val detail: String? = null,
    val startState: PhoneState,
    val endState: PhoneState = startState,
    /** Time we were really running. Android can freeze the process mid-run, and that does not count. */
    val activeMillis: Long = 0,
    val longestFreezeMillis: Long = 0,
    val wasOnPower: Boolean = startState.onPower,
    val wasInCar: Boolean = startState.inCar,
    val gpu: GpuTally = GpuTally(),
    val photos: PhotoTally = PhotoTally(),
) {
    /** Records that we are still alive. A gap well above [interval] means that Android froze us. */
    fun beat(now: Long, state: PhoneState, interval: Long): WakeEntry {
        val gap = maxOf(0, now - lastBeat)
        val frozen = gap > interval * 3
        return copy(
            lastBeat = now,
            endState = state,
            activeMillis = if (frozen) activeMillis else activeMillis + gap,
            longestFreezeMillis = if (frozen) maxOf(longestFreezeMillis, gap) else longestFreezeMillis,
            wasOnPower = wasOnPower || state.onPower,
            wasInCar = wasInCar || state.inCar,
        )
    }

    /** The battery state can lag behind, so only count a removed charger we have seen. */
    val chargerWasRemoved: Boolean get() = wasOnPower && !endState.onPower
}
