package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.DAY
import dk.latedeveloper.rules.Kind
import dk.latedeveloper.rules.Language
import dk.latedeveloper.rules.Moment
import dk.latedeveloper.rules.State
import kotlinx.coroutines.runBlocking
import java.io.File
import kotlin.io.path.createTempDirectory
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** A photo is shared to the app. */
class AskTest {
    private val folder = createTempDirectory().toFile()
    private val library = FakeLibrary()
    private val album = FakeAlbum()
    private val previews = FakePreviews()
    private var now = NOW
    private val room = Darkroom(library, FakeEyes(), album, previews, folder, clock = { Moment(now, 0) }, seed = { 7uL })
    private val visit = Visit(room, Choice(File(folder, "freedom")))
    @AfterTest fun clean() { folder.deleteRecursively() }

    private val taken = NOW - 400 * DAY

    @Test fun `it is developed and shown at once, also without access to the library`() = runBlocking<Unit> {
        library.access = false
        val item = assertNotNull(room.ask(library.hand(1, now, taken))).item
        assertEquals(Kind.ASKED to State.SHOWN, item.kind to item.state)
        assertNotNull(item.photos.single().recipe)
        assertTrue(previews.has(item.photos.single().photo))
        assertEquals(item, room.next())
        assertEquals("This one was your idea.", room.words(item, Language.ENGLISH)!!.title)
        assertNotNull(room.before(item.id, item.photos.single().photo))
    }

    @Test fun `keeping it saves the private copy, which is then let go`() = runBlocking {
        library.access = false
        val item = room.ask(library.hand(1, now))!!.item
        room.decide(item.id, setOf(item.photos.single().photo))
        room.saveKept()
        assertEquals(listOf(-2L), album.saved.map { it.first })
        assertEquals(State.SAVED, room.shelf[item.id]!!.state)
        now += DAY
        room.run()
        assertTrue(library.handed.isEmpty())
    }

    @Test fun `the original in the library is used if it can be recognised`() = runBlocking {
        library.add(1, taken)
        room.run()
        for (item in room.shelf.all.value) room.shelf.remove(item.id)
        val item = room.ask(library.hand(1, now, taken))!!.item
        assertEquals(1L, room.original(item.photos.single().photo)!!.mediaId)
        assertTrue(library.handed.isEmpty(), "no copy is needed")
    }

    @Test fun `an edited copy is not taken for the original`() = runBlocking {
        library.add(1, taken)
        room.run()
        for (item in room.shelf.all.value) room.shelf.remove(item.id)
        // The same shapes, much darker.
        val scene = library.scene(1)
        val darker = drawn(120, 90) { x, y -> grey((scene.argb[y * 120 + x] and 255) / 3) }
        val item = room.ask(library.hand(1, now, taken, picture = darker))!!.item
        assertEquals(-2L, room.original(item.photos.single().photo)!!.mediaId)
    }

    @Test fun `if it is already waiting, that suggestion opens`() = runBlocking {
        library.add(1, taken)
        room.run()
        val waiting = room.shelf.all.value.single()
        val item = room.ask(library.hand(1, now, taken))!!.item
        assertEquals(waiting.id to State.SHOWN, item.id to item.state)
        assertEquals(item.id, room.ask(library.hand(1, now, taken))!!.item.id)
        assertEquals(1, room.shelf.all.value.size)
    }

    @Test fun `sharing the same picture twice opens the same one`() = runBlocking {
        val first = room.ask(library.hand(1, now))!!.item
        now += 60
        assertEquals(first.id, room.ask(library.hand(1, now))!!.item.id)
    }

    @Test fun `a photo that was binned or saved can be asked for again`() = runBlocking {
        library.add(1, taken)
        room.run()
        val first = room.next()!!
        room.show(first.id)
        room.decide(first.id, emptySet())
        val second = room.ask(library.hand(1, now, taken))!!.item
        assertEquals(State.SHOWN, second.state)
        assertTrue(room.binned().isEmpty(), "it isn't in the bin as well")
        room.decide(second.id, setOf(second.photos.single().photo))
        room.saveKept()
        val third = room.ask(library.hand(1, now, taken))!!.item
        assertNotEquals(second.id, third.id)
        assertEquals(State.SHOWN, third.state)
    }

    @Test fun `one that is kept but not saved yet can be asked for again, and is only saved again if it is kept again`() = runBlocking {
        val first = room.ask(library.hand(1, now))!!.item
        val key = first.photos.single().photo
        room.decide(first.id, setOf(key))
        val second = room.ask(library.hand(1, now))!!.item
        assertEquals(State.SHOWN, second.state)
        assertNotEquals(first.id, second.id)
        room.saveKept()
        assertEquals(1, album.saved.size)
        room.decide(second.id, emptySet())
        room.saveKept()
        assertEquals(1, album.saved.size)
        assertEquals(State.SAVED, room.shelf[first.id]!!.state)
    }

    @Test fun `it teaches the app about the style only`() = runBlocking {
        val item = room.ask(library.hand(1, now))!!.item
        val style = item.photos.single().recipe!!.style.name
        room.decide(item.id, item.photos.map { it.photo }.toSet())
        assertEquals(setOf("style.$style"), room.notes.current.taste.keys)
    }

    @Test fun `it is never notified about, and the app doesn't pick it by itself`() = runBlocking {
        val item = room.ask(library.hand(1, now))!!.item
        room.shelf.change(item.id) { it.copy(state = State.WAITING, shownAt = null) }
        assertNull(room.tell(Language.ENGLISH))
        library.add(2, taken)
        room.run()
        assertEquals(1, room.shelf.all.value.count { it.kind != Kind.ASKED })
    }

    @Test fun `binned, it can be put back for 30 days, and then the copy is gone`() = runBlocking {
        library.access = false
        val item = room.ask(library.hand(1, now))!!.item
        room.decide(item.id, emptySet())
        now += 29 * DAY
        room.run()
        assertEquals(State.SHOWN, room.putBack(item.id)!!.state)
        room.decide(item.id, emptySet())
        now += 31 * DAY
        room.run()
        assertTrue(library.handed.isEmpty())
    }

    @Test fun `it has only started once it has looked in the library itself`() = runBlocking {
        assertFalse(room.hasStarted)
        room.ask(library.hand(1, now))
        assertFalse(room.hasStarted, "that was the user's choice")
        library.add(10, taken - 90 * DAY)
        room.run()
        assertTrue(room.hasStarted)
    }

    @Test fun `without an answer it expires, and the copy goes`() = runBlocking {
        library.access = false
        val item = room.ask(library.hand(1, now))!!.item
        now += 29 * DAY
        room.run()
        assertEquals(State.SHOWN, room.shelf[item.id]!!.state)
        assertTrue(previews.has(item.photos.single().photo))
        now += DAY
        room.run()
        assertEquals(State.EXPIRED, room.shelf[item.id]!!.state)
        assertTrue(library.handed.isEmpty())
    }

    @Test fun `a run with a library leaves it alone`() = runBlocking {
        for (i in 10L until 20) library.add(i, taken - i * 9 * DAY)
        val item = room.ask(library.hand(1, now))!!.item
        now += DAY
        room.run()
        assertEquals(item, room.shelf[item.id])
        assertEquals(1, library.handed.size)
    }

    @Test fun `the visit goes to the photo, or says that it can't be read`() = runBlocking {
        visit.ask { library.hand(1, now) }
        assertIs<Place.Look>(visit.place.value)
        visit.keep()
        assertEquals(Place.Kept, visit.place.value)
        visit.ask { library.hand(2, now, readable = false) }
        assertEquals(Place.Unreadable, visit.place.value)
        assertTrue(library.handed.keys.none { it == -3L })
        visit.back()
        visit.ask { null }
        assertEquals(Place.Unreadable, visit.place.value)
        visit.moveOn()
        assertEquals(Place.Front, visit.place.value)
    }

    @Test fun `from a series that is ready, that photo comes up`() = runBlocking {
        for (i in 0L until 12) library.add(100 + i, NOW - 60 * DAY + i * 7_200, place = 38.72 to -9.14, shade = 60)
        for (i in 0L until 30) library.add(1 + i, NOW - (100 + i * 5) * DAY, place = 55.68 to 12.57)
        room.run()
        val trip = room.shelf.all.value.single { it.kind == Kind.TRIP }
        val key = trip.photos.last().photo
        val id = room.original(key)!!.mediaId
        visit.ask { library.hand(id, now, NOW - 60 * DAY + (id - 100) * 7_200, picture = library.scene(id, 60)) }
        val look = assertIs<Place.Look>(visit.place.value)
        assertEquals(trip.id to key, look.id to look.review.current)
    }
}
