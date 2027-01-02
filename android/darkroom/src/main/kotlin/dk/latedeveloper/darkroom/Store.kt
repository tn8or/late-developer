package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.Measured
import dk.latedeveloper.rules.Moment
import dk.latedeveloper.rules.RecipeJson
import dk.latedeveloper.rules.Shaken
import dk.latedeveloper.rules.Suggestion
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption.ATOMIC_MOVE
import java.nio.file.StandardCopyOption.REPLACE_EXISTING
import java.util.UUID
import kotlin.math.abs

private val json = Json { ignoreUnknownKeys = true; explicitNulls = false }

/** The old file or the new one, never half of it. */
internal fun File.replaceWith(text: String) {
    parentFile.mkdirs()
    val next = File(parentFile, "$name.next")
    next.writeText(text)
    Files.move(next.toPath(), toPath(), REPLACE_EXISTING, ATOMIC_MOVE)
}

/** The buffer: one small file for each suggestion. */
class Shelf(private val folder: File) {
    private val state = MutableStateFlow(read())
    val all: StateFlow<List<Suggestion>> = state.asStateFlow()

    operator fun get(id: String): Suggestion? = all.value.find { it.id == id }

    @Synchronized fun add(suggestion: Suggestion) {
        file(suggestion.id).replaceWith(RecipeJson.encode(suggestion))
        state.value = state.value.filter { it.id != suggestion.id } + suggestion
    }

    /** Null, with nothing changed, if the suggestion is gone or [step] says no. */
    @Synchronized fun change(id: String, step: (Suggestion) -> Suggestion?): Suggestion? =
        get(id)?.let(step)?.also(::add)

    @Synchronized fun remove(id: String) {
        file(id).delete()
        state.value = state.value.filter { it.id != id }
    }

    private fun file(id: String) = File(folder, "$id.json")

    /** A file that can't be read, or comes from a newer version of the app, is left where it is. */
    private fun read(): List<Suggestion> = folder.listFiles { file -> file.extension == "json" }.orEmpty()
        .mapNotNull { file -> runCatching { RecipeJson.decode(file.readText()) }.getOrNull() }
        .sortedWith(compareBy({ it.createdAt }, { it.id }))
}

/** The frame of a photo's own video that is better than the photo. */
@Serializable
data class SharperMoment(
    /** Into the video. */
    val seconds: Double,
    val score: Double,
    val shaken: Double,
    val measured: List<Double>,
) {
    val light: Measured get() = measured.asMeasured()
}

private fun List<Double>.asMeasured() = Measured(this[0], this[1], this[2], this[3], this[4], this[5], this[6], this[7])

private const val SAME_LIGHT = 0.03

/** What was found the one time a photo was looked at. Never where faces are. */
@Serializable
data class LookedAt(
    val mediaId: Long,
    val modified: Long,
    val size: Long,
    /** The photo's name in the buffer, see [Fingerprint]. */
    val key: String,
    /** Seconds since 1970, and the offset from UTC there. */
    val taken: Long,
    val offset: Int,
    val latitude: Double? = null,
    val longitude: Double? = null,
    val score: Double,
    /** See [Shaken]. Null if the photo was looked at before this was measured. */
    val shaken: Double? = null,
    val look: String,
    val measured: List<Double>,
    val isScreenshot: Boolean = false,
    /** A photo of a television, a laptop or a phone. Only known once it was about to be developed. */
    val isOfScreen: Boolean = false,
    /** It could not be opened, so it is never suggested. */
    val isBroken: Boolean = false,
    /** It would come out almost as it is, so a copy would be the same photo twice. Only known once it was about to be developed. */
    val isAlike: Boolean = false,
    /** Whether its video was searched for a sharper moment. Only done when the user allows it, see [dk.latedeveloper.rules.Freedom]. */
    val isSought: Boolean = false,
    val sharper: SharperMoment? = null,
    /** The model that took it. Not known for photos looked at before the app asked. */
    val camera: String? = null,
) {
    val moment: Moment get() = Moment(taken, offset)
    val light: Measured get() = measured.asMeasured()

    fun isCurrent(photo: LibraryPhoto) = modified == photo.modified && size == photo.size

    /** Taken at the same time by the camera's clock, with the same shapes and the same light. */
    fun isSameShot(other: LookedAt) = taken + offset == other.taken + other.offset &&
        (look.toULong(16) xor other.look.toULong(16)).countOneBits() <= Fingerprint.MOST_BITS_APART &&
        measured.zip(other.measured).all { (a, b) -> abs(a - b) <= SAME_LIGHT }
}

/** Every photo that was looked at. New ones are added at the end of the file, so a large library costs little to keep. */
class LookBook(private val file: File) {
    private val byId = LinkedHashMap<Long, LookedAt>()
    private val idsByKey = HashMap<String, Long>()

    init {
        var lines = 0
        if (file.exists()) file.forEachLine { line ->
            lines++
            runCatching { json.decodeFromString<LookedAt>(line) }.getOrNull()?.let(::remember)
        }
        if (lines != byId.size) rewrite()
    }

    val all: List<LookedAt> @Synchronized get() = byId.values.toList()

    @Synchronized operator fun get(mediaId: Long): LookedAt? = byId[mediaId]
    @Synchronized fun withKey(key: String): LookedAt? = idsByKey[key]?.let(byId::get)

    @Synchronized fun add(photos: List<LookedAt>) {
        if (photos.isEmpty()) return
        photos.forEach(::remember)
        file.parentFile.mkdirs()
        file.appendText(photos.joinToString("") { json.encodeToString(it) + "\n" })
    }

    @Synchronized fun keepOnly(isWanted: (Long) -> Boolean) {
        if (byId.keys.retainAll(isWanted)) rewrite()
    }

    private fun remember(photo: LookedAt) {
        byId[photo.mediaId] = photo
        idsByKey.putIfAbsent(photo.key, photo.mediaId)
    }

    private fun rewrite() {
        idsByKey.clear()
        byId.values.forEach { idsByKey.putIfAbsent(it.key, it.mediaId) }
        file.replaceWith(byId.values.joinToString("") { json.encodeToString(it) + "\n" })
    }
}

@Serializable
data class Noted(
    /** Names this phone in the buffer's records. A random number, nothing about the phone itself. */
    val device: String,
    val taste: Map<String, Double> = emptyMap(),
    /** Why each single photo was picked, until it is decided on. */
    val reasons: Map<String, String> = emptyMap(),
    /** Suggestions that the user asked for a photo of, or took back out of the bin, until they are decided on. They are shown whatever they look like. */
    val wanted: Set<String> = emptySet(),
    val lastNotified: Long? = null,
    /** The suggestion it was about. */
    val lastTold: String? = null,
    /** See [Darkroom.copies]. */
    val copies: Map<String, Map<String, Copy>> = emptyMap(),
)

/** How far the copy of a photo that was kept is. Without one it hasn't been started. */
@Serializable
enum class Copy {
    /** It may be in the album already, if the app was stopped at the wrong moment. */
    STARTED,
    SAVED,
    /** It is tried again later. */
    FAILED,
}

class Notes(private val file: File) {
    var current: Noted = runCatching { json.decodeFromString<Noted>(file.readText()) }.getOrNull()
        ?: Noted(UUID.randomUUID().toString()).also(::write)
        private set

    @Synchronized fun change(step: (Noted) -> Noted) {
        current = step(current)
        write(current)
    }

    private fun write(noted: Noted) = file.replaceWith(json.encodeToString(noted))
}
