package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.DAY
import dk.latedeveloper.rules.Kind
import dk.latedeveloper.rules.Moment
import dk.latedeveloper.rules.State
import dk.latedeveloper.rules.Suggestion
import kotlinx.coroutines.runBlocking
import java.io.File
import kotlin.io.path.createTempDirectory
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.test.fail

/** Photos that would come out almost as they are. */
class AlikeTest {
    private val folder = createTempDirectory().toFile()
    private val library = FakeLibrary()
    private val previews = FakePreviews()
    private val eyes = FakeEyes()
    @AfterTest fun clean() { folder.deleteRecursively() }

    private fun darkroom(folder: File = this.folder, seed: ULong = 7uL) =
        Darkroom(library, eyes, FakeAlbum(), previews, folder, clock = { Moment(NOW, 0) }, seed = { seed })
    private fun buffer() = Shelf(File(folder, "buffer")).all.value
    private fun key(id: Long) = LookBook(File(folder, "looked.jsonl"))[id]!!.key

    /** Light and dark enough, and grey, so there is hardly anything to do. Each has its dark part in another place. */
    private fun fine(id: Long) = drawn(120, 90) { x, _ -> ((x + id.toInt() * 7) % 120).let { grey(if (it < 60) 20 + it * 2 else 140 + (it - 60) * 110 / 60) } }

    private fun addFine(id: Long, taken: Long, place: Pair<Double, Double>? = null) {
        library.add(id, taken, place)
        library.entries[id]!!.sighting = Sighting(taken, 0, "Pixel", place?.first, place?.second, fine(id))
    }

    @Test fun `a photo that would look the same is not suggested, and not tried again`() = runBlocking {
        for (i in 1L..3) library.add(i, NOW - (400 + i * 9) * DAY)
        for (i in 4L..6) addFine(i, NOW - (400 + i * 9) * DAY)
        val room = darkroom().apply { run() }
        assertEquals(setOf(1L, 2L, 3L), buffer().map { room.original(it.photos.single().photo)!!.mediaId }.toSet())
        assertTrue((4L..6).all { id -> LookBook(File(folder, "looked.jsonl"))[id]!!.isAlike })
        var steps = 0
        darkroom().run { steps++ }
        assertEquals(0, steps)
    }

    @Test fun `a photo that the user asks for is always shown`() = runBlocking {
        val asked = darkroom().ask(library.hand(1, NOW, picture = fine(1)))
        assertEquals(State.SHOWN, assertNotNull(asked).item.state)
        darkroom().run()
        assertEquals(State.SHOWN, buffer().single().state)
    }

    @Test fun `a photo that is taken back is shown again`() = runBlocking {
        addFine(1, NOW - 400 * DAY)
        val room = darkroom().apply { run() }
        // From before the app left such photos out.
        room.shelf.add(Suggestion.new("old", Kind.SINGLE, listOf(key(1)), NOW, "test").copy(state = State.REJECTED, decidedAt = NOW))
        assertEquals(State.SHOWN, room.putBack("old")?.state)
        previews.kept.clear()
        room.run()
        assertEquals(listOf("old"), buffer().map { it.id }, "nor when it has to be developed again")
    }

    @Test fun `one that nobody answered isn't tried again in every series`() = runBlocking {
        for (i in 20L..40) library.add(i, NOW - (100 + i * 9) * DAY, 55.68 to 12.57)
        library.add(10, NOW - 60 * DAY, 38.72 to -9.14, shade = 60)
        library.add(11, NOW - 60 * DAY + 7_200, 38.72 to -9.14, shade = 60)
        addFine(12, NOW - 60 * DAY + 14_400, 38.72 to -9.14)
        // Too dull to come along, so the trip has just three with the one that is left out.
        library.add(13, NOW - 60 * DAY + 21_600, 38.72 to -9.14, shade = -60)
        // Whether he goes for the trip or for single photos first is left to chance.
        for (seed in 1uL..8uL) {
            val room = darkroom(File(folder, "$seed"), seed).apply { run() }
            val key = LookBook(File(folder, "$seed/looked.jsonl"))[12]!!.key
            for (item in room.shelf.all.value) room.shelf.remove(item.id)
            room.shelf.add(Suggestion.new("old", Kind.SINGLE, listOf(key), NOW, "test").copy(state = State.EXPIRED, decidedAt = NOW))
            val known = library.entries.getValue(12).sighting!!.picture
            eyes.thingsIn = { if (it.argb.contentEquals(known.argb)) fail("developed again"); emptyList() }
            room.run()
            eyes.thingsIn = { emptyList() }
        }
    }

    @Test fun `what was kept of a series stays`() = runBlocking {
        library.add(1, NOW - 100 * DAY)
        library.add(2, NOW - 90 * DAY)
        addFine(3, NOW - 80 * DAY)
        val room = darkroom().apply { run() }
        for (item in buffer()) room.shelf.remove(item.id)
        room.shelf.add(Suggestion.new("trip", Kind.TRIP, listOf(key(1), key(2), key(3)), NOW, "test").let { trip ->
            trip.copy(photos = trip.photos.map { if (it.photo == key(3)) it else it.copy(kept = true) })
        })
        room.run()
        assertEquals(listOf(key(1), key(2)), room.shelf["trip"]!!.photos.map { it.photo })
    }

    @Test fun `a series does without it`() = runBlocking {
        library.add(1, NOW - 100 * DAY)
        for (i in 10L..14) library.add(i, NOW - 60 * DAY + i * 7_200)
        addFine(15, NOW - 60 * DAY + 15 * 7_200)
        val room = darkroom()
        room.run()
        for (item in buffer()) room.shelf.remove(item.id)
        room.shelf.add(Suggestion.new("trip", Kind.TRIP, (10L..13).map(::key) + key(15), NOW, "test"))
        room.shelf.add(Suggestion.new("short", Kind.TRIP, listOf(key(14), key(1), key(15)), NOW, "test"))
        room.run()
        assertEquals((10L..13).map(::key), room.shelf["trip"]!!.photos.map { it.photo })
        assertNull(room.shelf["short"], "two are no series")
    }
}
