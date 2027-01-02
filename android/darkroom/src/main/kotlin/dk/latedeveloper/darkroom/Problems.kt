package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.ErrorReport
import dk.latedeveloper.rules.RecipeJson
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.Serializable
import java.io.File
import java.io.IOException

/** Something that went wrong, as it is sent if the user wants to. */
@Serializable
data class Problem(val report: ErrorReport, val sending: Sending = Sending.NO) {
    enum class Sending { NO, GOING, FAILED, SENT }
}

/** Keeps the newest error on the phone, so the user can send it to the developer. Never sends anything by itself. */
class Problems(private val file: File, /** Adds the phone's model and the versions. */ private val describe: (String) -> ErrorReport) {
    private val state = MutableStateFlow(runCatching { RecipeJson.json.decodeFromString<Problem>(file.readText()) }.getOrNull())
    val newest: StateFlow<Problem?> = state.asStateFlow()

    /** [text] may never say which photo it was. The same error again changes nothing, so nobody is asked to send it twice. */
    @Synchronized fun note(text: String) {
        val report = describe(text)
        if (report != state.value?.report) keep(Problem(report))
    }

    /** Sends [report] if it is still the newest, so what is sent is always what the user was looking at. */
    suspend fun send(report: ErrorReport, post: suspend (ErrorReport) -> Boolean) {
        if (!move(report, Problem.Sending.GOING) { it == Problem.Sending.NO || it == Problem.Sending.FAILED }) return
        val isReceived = post(report)
        move(report, if (isReceived) Problem.Sending.SENT else Problem.Sending.FAILED) { it == Problem.Sending.GOING }
    }

    @Synchronized private fun move(report: ErrorReport, to: Problem.Sending, from: (Problem.Sending) -> Boolean): Boolean {
        val at = state.value?.takeIf { it.report == report && from(it.sending) } ?: return false
        val next = at.copy(sending = to)
        if (to == Problem.Sending.SENT) keep(next) else state.value = next
        return true
    }

    private fun keep(problem: Problem) {
        state.value = problem
        // What went wrong may be that there is no room left. Then it is only remembered until the app is closed.
        try { file.replaceWith(RecipeJson.json.encodeToString(problem)) } catch (_: IOException) { }
    }

    companion object {
        /**
         * What kind of error it is and where in the app it happened. Never its message, which can name a photo.
         * Android's own code, such as ENOSPC for a full phone, is the one thing that is taken from a message.
         */
        fun name(e: Throwable): String {
            val place = e.stackTrace.firstOrNull { it.className.startsWith("dk.latedeveloper") }
            val cause = e.cause?.let { " from ${kind(it)}" }.orEmpty()
            return "${kind(e)}$cause at ${place?.fileName}:${place?.lineNumber}"
        }

        private fun kind(e: Throwable): String {
            val name = e.javaClass.simpleName.ifEmpty { e.javaClass.name.substringAfterLast('.') }
            val code = if (name == "ErrnoException") e.message?.let { Regex("""^\w+ failed: (E[A-Z0-9]+)\b""").find(it)?.groupValues?.get(1) } else null
            return if (code == null) name else "$name $code"
        }
    }
}
