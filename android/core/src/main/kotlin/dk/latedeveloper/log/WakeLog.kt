package dk.latedeveloper.log

import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json

/**
 * The log on disk, one small file per entry, so a killed run costs at most its last heartbeat.
 *
 * Reading it closes the runs that a previous process never finished, so there must be only one
 * per process. [whyKilled] may know what happened to them.
 */
class WakeLog(private val folder: File, whyKilled: (WakeEntry) -> String? = { null }) {
    private val state = MutableStateFlow<List<WakeEntry>>(emptyList())
    private val error = MutableStateFlow<String?>(null)

    /** Newest first. */
    val entries: StateFlow<List<WakeEntry>> = state.asStateFlow()
    val writeError: StateFlow<String?> = error.asStateFlow()

    init {
        folder.mkdirs()
        state.value = folder.listFiles { file -> file.extension == "json" }.orEmpty()
            .mapNotNull(::read)
            .sortedByDescending { it.start }
        state.value.filter { it.outcome == WakeOutcome.RUNNING }.forEach {
            save(it.copy(outcome = WakeOutcome.KILLED, detail = whyKilled(it) ?: it.detail))
        }
    }

    @Synchronized
    fun save(entry: WakeEntry) {
        val others = state.value.filter { it.id != entry.id }
        state.value = (others + entry).sortedByDescending { it.start }
        try {
            val draft = File(folder, "${entry.id}.tmp")
            draft.writeText(json.encodeToString(WakeEntry.serializer(), entry))
            Files.move(draft.toPath(), File(folder, "${entry.id}.json").toPath(),
                StandardCopyOption.REPLACE_EXISTING, StandardCopyOption.ATOMIC_MOVE)
            error.value = null
        } catch (e: IOException) {
            error.value = e.message ?: e.toString()
        }
    }

    private fun read(file: File): WakeEntry? = try {
        json.decodeFromString(WakeEntry.serializer(), file.readText())
    } catch (_: SerializationException) {
        null
    } catch (_: IOException) {
        null
    }

    private companion object {
        val json = Json {
            ignoreUnknownKeys = true
            encodeDefaults = true   // so a file can be read without the code beside it
        }
    }
}
