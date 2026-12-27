package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.Freedom
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.io.File

/** How far the user lets the app go with a photo. Kept on the phone. */
class Choice(private val file: File) {
    private val state = MutableStateFlow(Freedom.chosen(runCatching { file.readText() }.getOrNull()))

    val all: StateFlow<Freedom> = state.asStateFlow()
    val current: Freedom get() = state.value

    /** Does nothing if [freedom] isn't ready. */
    @Synchronized fun choose(freedom: Freedom) {
        if (!freedom.isReady || freedom == current) return
        file.replaceWith(freedom.key)
        state.value = freedom
    }
}
