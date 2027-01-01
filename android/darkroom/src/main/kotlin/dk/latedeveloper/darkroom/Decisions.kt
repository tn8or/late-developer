package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.RecipeJson
import kotlinx.serialization.Serializable
import java.io.File

/** The settings he asks about once, until the user has decided. In the order he asks, and a new one is asked about by itself. */
enum class Setting { PEOPLE, MOMENT, STATISTICS }

/** Which settings the user has answered, so that he doesn't ask again. What was chosen is kept with each setting. */
class Decisions(private val file: File) {
    @Serializable
    private data class Stored(val settled: Set<Setting> = emptySet(), val askedOn: Long? = null)

    private var stored = runCatching { RecipeJson.json.decodeFromString<Stored>(file.readText()) }.getOrNull() ?: Stored()

    /** The day he last began to ask. */
    val askedOn: Long? get() = synchronized(this) { stored.askedOn }

    fun isSettled(setting: Setting): Boolean = synchronized(this) { setting in stored.settled }
    fun settle(setting: Setting) = change { it.copy(settled = it.settled + setting) }
    fun hasAsked(today: Long) = change { it.copy(askedOn = today) }

    @Synchronized private fun change(step: (Stored) -> Stored) {
        val next = step(stored)
        if (next == stored) return
        file.replaceWith(RecipeJson.json.encodeToString(next))
        stored = next
    }
}
