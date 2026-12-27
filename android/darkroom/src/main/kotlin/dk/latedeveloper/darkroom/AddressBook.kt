package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.Acquaintances
import dk.latedeveloper.rules.Box
import dk.latedeveloper.rules.Likeness
import dk.latedeveloper.rules.Picture
import dk.latedeveloper.rules.Sighting.Kind
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.io.File
import java.nio.ByteBuffer
import java.util.Base64
import java.util.UUID
import dk.latedeveloper.rules.Sighting as Seen

/** A face or an animal in a picture, and the numbers a model gives for what it looks like. */
class Figure(val kind: Kind, val box: Box, val look: FloatArray)

/** Tells faces and animals apart from others of their kind. Only [AddressBook] asks it. */
fun interface Recogniser : AutoCloseable {
    fun figures(picture: Picture): List<Figure>
    /** After a run. */
    override fun close() = Unit
}

private val json = Json { ignoreUnknownKeys = true; explicitNulls = false }

/**
 * The people and animals in the photos, and what the user calls them. It stays on this phone, in [folder], which must
 * be left out of backups. Until the user has said yes nothing is opened, looked at or stored.
 */
class AddressBook(private val folder: File) {
    private val book = File(folder, "names.json")
    private val pages = File(folder, "looks.jsonl")

    private val state = MutableStateFlow(runCatching { json.decodeFromString<Acquaintances>(book.readText()) }.getOrNull() ?: Acquaintances())
    val all: StateFlow<Acquaintances> = state.asStateFlow()
    val isOn: Boolean get() = state.value.isOn

    /** By the photo's name in the buffer. */
    private val seen = LinkedHashMap<String, Page>()
    /** Goes up when everything is deleted, so a photo that was being looked at just then isn't added afterwards. */
    private var volume = 0
    /** Photos with someone in them since the names were written. */
    private var unsaved = 0

    init {
        var lines = 0
        if (isOn && pages.exists()) pages.forEachLine { line ->
            lines++
            runCatching { json.decodeFromString<Page>(line) }.getOrNull()?.let { seen[it.photo] = it }
        }
        // The names are written last. Without them a photo has to be looked at again.
        val known = state.value.sightings.mapTo(HashSet()) { it.id }
        seen.values.removeAll { page -> page.figures.any { it.id !in known } }
        if (!isOn) folder.deleteRecursively() else if (lines != seen.size) rewrite()
    }

    /** The user said yes. */
    @Synchronized fun turnOn() = write(state.value.turnOn())

    /** The user said no, or changed their mind. Every face and name is deleted at once. */
    @Synchronized fun turnOff() {
        volume++
        unsaved = 0
        seen.clear()
        folder.deleteRecursively()
        state.value = Acquaintances()
    }

    /** What the user says about someone: a name, "you know them already", "that's not them". */
    @Synchronized fun change(step: (Acquaintances) -> Acquaintances) {
        if (isOn) write(step(state.value).also { require(it.isOn) { "Use turnOff, which also deletes the faces" } })
    }

    /** Whether [photo] has been looked at since it was last [modified]. */
    @Synchronized fun hasSeen(photo: String, modified: Long): Boolean = seen[photo]?.modified == modified

    /** Finds out who is in a photo. False, without opening it, if the user hasn't said yes. */
    suspend fun look(photo: String, modified: Long, recogniser: Recogniser, open: suspend () -> Picture?): Boolean {
        val before = synchronized(this) { if (isOn) volume else null } ?: return false
        val picture = open()
        // The user may have said no while the photo was being opened.
        if (synchronized(this) { volume != before }) return false
        val figures = picture?.let(recogniser::figures).orEmpty()
        return add(photo, modified, figures, before)
    }

    @Synchronized private fun add(photo: String, modified: Long, figures: List<Figure>, before: Int): Boolean {
        if (volume != before) return false
        val isAgain = seen.remove(photo) != null
        var people = state.value.remove(photo)
        val notes = figures.map { figure ->
            val id = UUID.randomUUID().toString()
            val group = when (val answer = Likeness.find(figure.look, figure.kind, looks(people, figure.kind), owners(people))) {
                is Likeness.Group -> answer.id
                Likeness.New -> UUID.randomUUID().toString()
                Likeness.Unsure -> null
            }
            people = people.add(Seen(id, photo, figure.kind, group))
            Note(id, figure.box.run { listOf(x, y, width, height) }, pack(figure.look)).also { fresh[id] = it }
        }
        fresh.clear()
        val page = Page(photo, modified, notes)
        seen[photo] = page
        if (isAgain) rewrite() else { folder.mkdirs(); pages.appendText(json.encodeToString(page) + "\n") }
        if (people != state.value) {
            state.value = people
            // The whole file is written each time, so not for every photo.
            if (++unsaved >= SAVE_EVERY) save()
        }
        return true
    }

    /** Follow a run of [look] with this. What isn't saved is only looked at again. */
    @Synchronized fun save() { if (unsaved > 0) write(state.value) }

    /** Forgets the photos that are gone from the library. */
    @Synchronized fun keepOnly(photos: Set<String>) {
        val gone = seen.keys - photos
        if (gone.isEmpty()) return
        seen.keys.removeAll(gone)
        rewrite()
        write(gone.fold(state.value) { people, photo -> people.remove(photo) })
    }

    /** Where in its photo a face or an animal is, to show it when the app asks who it is. */
    @Synchronized fun place(sighting: String): Box? {
        val photo = state.value.sightings.find { it.id == sighting }?.photo ?: return null
        return seen[photo]?.figures?.find { it.id == sighting }?.box
    }

    /** The ones in a group that nobody has named. The largest in its photo comes first, because it shows best who it is. */
    fun unnamed(group: String): List<Seen> = largestFirst(all.value.unnamed(group))

    /** Everyone the user agrees is them, the largest first. */
    fun faces(id: String): List<Seen> = largestFirst(all.value.let { now -> now.sightings.filter { now.who(it)?.id == id } })

    @Synchronized private fun largestFirst(sightings: List<Seen>): List<Seen> {
        val sizes = HashMap<String, Double>()
        for (sighting in sightings) for (note in seen[sighting.photo]?.figures.orEmpty()) sizes[note.id] = note.box.width * note.box.height
        return sightings.sortedByDescending { sizes[it.id] ?: 0.0 }
    }

    /** Those in the photo that is being added, which are not on a page yet. */
    private val fresh = HashMap<String, Note>()

    private fun looks(people: Acquaintances, kind: Kind): Map<String, List<FloatArray>> {
        val notes = HashMap<String, Note>(fresh)
        for (page in seen.values) for (note in page.figures) notes[note.id] = note
        return people.sightings.filter { it.kind == kind && it.group != null }
            .groupBy({ it.group!! }, { notes[it.id]?.look }).mapValues { it.value.filterNotNull() }
    }

    private fun owners(people: Acquaintances) = people.known.flatMap { someone -> someone.groups.map { it to someone.id } }.toMap()

    private fun write(people: Acquaintances) {
        book.replaceWith(json.encodeToString(people))
        unsaved = 0
        state.value = people
    }

    private fun rewrite() = pages.replaceWith(seen.values.joinToString("") { json.encodeToString(it) + "\n" })

    /** A photo that has been looked at, also when nobody was in it. */
    @Serializable
    private class Page(val photo: String, val modified: Long, val figures: List<Note>)

    @Serializable
    private class Note(val id: String, val place: List<Double>, val packed: String) {
        val box get() = Box(place[0], place[1], place[2], place[3])
        val look: FloatArray by lazy { unpack(packed) }
    }

    private companion object {
        const val SAVE_EVERY = 25

        fun pack(look: FloatArray): String =
            Base64.getEncoder().encodeToString(ByteBuffer.allocate(look.size * 4).apply { asFloatBuffer().put(look) }.array())

        fun unpack(text: String): FloatArray =
            ByteBuffer.wrap(Base64.getDecoder().decode(text)).asFloatBuffer().let { numbers -> FloatArray(numbers.remaining()).also(numbers::get) }
    }
}
