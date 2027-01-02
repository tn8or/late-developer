package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.DAY
import dk.latedeveloper.rules.Edit
import dk.latedeveloper.rules.ErrorReport
import dk.latedeveloper.rules.RecipeJson
import dk.latedeveloper.rules.Report
import dk.latedeveloper.rules.Statistics
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URI

/** Keeps the anonymous statistics on the phone until they are sent. What they hold is decided by [Statistics]. */
class Tally(private val file: File) {
    @Serializable
    private data class Stored(val statistics: Statistics = Statistics(), /** Never sent. */ val lastTried: Long? = null)

    private var stored = runCatching { RecipeJson.json.decodeFromString<Stored>(file.readText()) }.getOrNull() ?: Stored()
    private val state = MutableStateFlow(stored.statistics)
    private val sending = Mutex()

    val all: StateFlow<Statistics> = state.asStateFlow()
    val current: Statistics get() = state.value

    /** A no deletes what hasn't been sent. */
    fun choose(yes: Boolean) = change { Stored(it.statistics.choosing(yes), it.lastTried.takeIf { yes }) }

    fun count(edits: List<Edit>, now: Long) = change { it.copy(statistics = it.statistics.counting(edits, now)) }

    /** At most one try a day, and nothing is taken out of the count unless [post] says that it was received. */
    suspend fun send(app: String, now: () -> Long, post: suspend (Report) -> Boolean) = sending.withLock {
        val lastTried = synchronized(this) { stored.lastTried }
        // A clock that was set back must not stop it for good.
        val hasJustTried = lastTried != null && now() - lastTried in 0 until DAY
        if (!current.isDue(now()) || hasJustTried) return@withLock
        change { it.copy(lastTried = now()) }
        val report = Report(app = app, edits = current.edits)
        // It may have been turned off at this very moment.
        if (report.edits.isEmpty()) return@withLock
        if (post(report)) change { Stored(it.statistics.sent(report, now())) }
    }

    @Synchronized private fun change(step: (Stored) -> Stored) {
        val next = step(stored)
        if (next == stored) return
        stored = next
        file.replaceWith(RecipeJson.json.encodeToString(next))
        state.value = next.statistics
    }
}

/** Sends a report or an error, and nothing else. This is the only place where the app uses the network. */
class Mail(private val address: String) {
    /** Whether it was received. */
    suspend fun send(report: Report): Boolean = post(RecipeJson.json.encodeToString(report))
    suspend fun send(report: ErrorReport): Boolean = post(RecipeJson.json.encodeToString(report))

    private suspend fun post(letter: String): Boolean = withContext(Dispatchers.IO) {
        try {
            val call = URI(address).toURL().openConnection() as HttpURLConnection
            try {
                call.requestMethod = "POST"
                call.instanceFollowRedirects = false
                call.useCaches = false
                call.connectTimeout = TIMEOUT
                call.readTimeout = TIMEOUT
                call.setRequestProperty("Content-Type", "application/json")
                // The one Android would add names the phone's model.
                call.setRequestProperty("User-Agent", "LateDeveloper")
                call.doOutput = true
                val body = letter.encodeToByteArray()
                call.setFixedLengthStreamingMode(body.size)
                call.outputStream.use { it.write(body) }
                call.responseCode == RECEIVED
            } finally {
                call.disconnect()
            }
        } catch (_: IOException) {
            false
        }
    }

    companion object {
        private const val RECEIVED = 204
        private const val TIMEOUT = 20_000

        /** The two or three numbers at the start of the app's version, or null if it has none. */
        fun version(name: String): String? = Regex("""^\d+\.\d+(\.\d+)?""").find(name)?.value
    }
}
