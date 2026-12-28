package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.Box
import dk.latedeveloper.rules.Crop
import dk.latedeveloper.rules.DAY
import dk.latedeveloper.rules.Kind
import dk.latedeveloper.rules.Moment
import dk.latedeveloper.rules.State
import kotlinx.coroutines.runBlocking
import java.io.File
import kotlin.io.path.createTempDirectory
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class VisitTest {
    private val folder = createTempDirectory().toFile()
    private val library = FakeLibrary()
    private val eyes = FakeEyes()
    private val album = FakeAlbum()
    private var now = NOW
    private val previews = FakePreviews()
    private val room = Darkroom(library, eyes, album, previews, folder, clock = { Moment(now, 0) }, seed = { 7uL })
    private val visit = Visit(room)
    @AfterTest fun clean() { folder.deleteRecursively() }

    private fun single() = runBlocking {
        library.add(1, NOW - 400 * DAY)
        room.run()
        visit.look()
        assertIs<Place.Look>(visit.place.value).id
    }

    private fun series() = runBlocking {
        for (i in 0L until 12) library.add(100 + i, NOW - 60 * DAY + i * 7_200, place = 38.72 to -9.14, shade = 60)
        for (i in 0L until 30) library.add(1 + i, NOW - (100 + i * 5) * DAY, place = 55.68 to 12.57)
        room.run()
        for (other in room.shelf.all.value.filter { it.kind != Kind.TRIP }) room.shelf.remove(other.id)
        visit.look()
        assertIs<Place.Look>(visit.place.value)
    }

    @Test fun `the find on the front page stays until the next visit, also when one with newer photos gets ready`() = runBlocking {
        for (i in 0L until 60) library.add(1 + i, NOW - (400 + i * 9) * DAY)
        room.run()
        room.next()!!.let { room.show(it.id); room.decide(it.id, emptySet()) }
        now += 2 * DAY
        val first = visit.front()!!.id
        library.add(200, now - 3_600, shade = 40)
        room.run()
        val newer = room.next()!!.id
        assertNotEquals(first, newer)
        assertEquals(first, visit.front()!!.id)

        visit.leave()
        visit.arrive()
        assertEquals(newer, visit.front()!!.id)
        visit.look()
        assertEquals(newer, assertIs<Place.Look>(visit.place.value).id)
    }

    @Test fun `with nothing ready, looking goes nowhere`() {
        visit.look()
        assertEquals(Place.Front, visit.place.value)
    }

    @Test fun `back from the licences is the log, and from there the front`() = runBlocking {
        visit.openLog()
        visit.openLicences()
        assertEquals(Place.Licences, visit.place.value)
        assertTrue(visit.back())
        assertEquals(Place.Log, visit.place.value)
        assertTrue(visit.back())
        assertEquals(Place.Front, visit.place.value)
    }

    @Test fun `back from how far he may go is the log`() = runBlocking {
        visit.openHowFar()
        assertEquals(Place.HowFar, visit.place.value)
        visit.back()
        assertEquals(Place.Log, visit.place.value)
    }

    @Test fun `keeping a single photo saves it`() = runBlocking {
        val id = single()
        visit.keep()
        assertEquals(Place.Kept, visit.place.value)
        assertEquals(State.SAVED, room.shelf[id]!!.state)
        assertEquals(1, album.saved.size)
        visit.moveOn()
        assertEquals(Place.Front, visit.place.value)
    }

    @Test fun `it never says saved when it isn't`() = runBlocking {
        album.works = false
        val id = single()
        visit.keep()
        assertEquals(Place.NotSaved, visit.place.value)
        assertEquals(State.KEPT, room.shelf[id]!!.state)
    }

    @Test fun `a binned photo can be put back and looked at again`() = runBlocking {
        val id = single()
        visit.bin()
        assertEquals(Place.Binned(id), visit.place.value)
        assertEquals(listOf(id), room.binned().map { it.id })
        visit.putBack(id)
        assertEquals(id, assertIs<Place.Look>(visit.place.value).id)
        assertTrue(room.binned().isEmpty())
    }

    @Test fun `the bin is emptied after 30 days`() = runBlocking {
        val id = single()
        visit.bin()
        now += 31 * DAY
        assertTrue(room.binned().isEmpty())
        visit.putBack(id)
        assertEquals(Place.Front, visit.place.value)
    }

    @Test fun `a series is decided when the user moves on`() = runBlocking {
        val start = series()
        val photos = start.review.photos
        assertTrue(photos.size >= 3)
        visit.bin()
        visit.keepRest()
        val done = assertIs<Place.Done>(visit.place.value)
        assertEquals(photos.size - 1, done.review.kept.size)
        assertEquals(State.SHOWN, room.shelf[start.id]!!.state)
        visit.moveOn()
        assertEquals(Place.Front, visit.place.value)
        assertEquals(State.SAVED, room.shelf[start.id]!!.state)
        assertEquals(photos.size - 1, album.saved.size)
    }

    @Test fun `putting one back from a series asks about it again`() = runBlocking {
        val first = series().review.current
        visit.bin()
        visit.keepRest()
        visit.putOneBack()
        assertEquals(first, assertIs<Place.Look>(visit.place.value).review.current)
        visit.keep()
        assertTrue(assertIs<Place.Done>(visit.place.value).review.binned.isEmpty())
    }

    @Test fun `leaving the app settles a finished series, and leaves an unfinished one alone`() = runBlocking {
        val id = series().id
        visit.keep()
        visit.leave()
        assertEquals(State.SHOWN, room.shelf[id]!!.state)
        assertIs<Place.Look>(visit.place.value)
        visit.keepRest()
        visit.leave()
        assertEquals(State.SAVED, room.shelf[id]!!.state)
        assertEquals(Place.Front, visit.place.value)
    }

    @Test fun `the crop can be undone and taken back`() = runBlocking {
        eyes.faces = listOf(Box(0.76, 0.72, 0.2, 0.25))
        val id = single()
        fun crop() = room.shelf[id]!!.photos.single().recipe!!.crop
        val first = assertNotNull(crop())
        visit.toggleCrop()
        assertNull(crop())
        val look = assertIs<Place.Look>(visit.place.value)
        assertEquals(setOf(look.review.current), look.uncropped)
        visit.toggleCrop()
        assertEquals(first, crop())
        assertTrue(assertIs<Place.Look>(visit.place.value).uncropped.isEmpty())
    }

    @Test fun `a photo that is deleted while it is looked at sends the user back`() = runBlocking {
        val id = single()
        visit.check()
        assertIs<Place.Look>(visit.place.value)
        room.shelf.remove(id)
        visit.check()
        assertEquals(Place.Front, visit.place.value)
        assertTrue(album.saved.isEmpty())
    }

    @Test fun `before shows the same part of the photo without the development`() = runBlocking {
        eyes.faces = listOf(Box(0.76, 0.72, 0.2, 0.25))
        val id = single()
        val key = room.shelf[id]!!.photos.single().photo
        val before = assertNotNull(room.before(id, key))
        val whole = library.entries.getValue(1).sighting!!.picture
        val crop = room.shelf[id]!!.photos.single().recipe!!.crop!!
        assertTrue(before.width < whole.width)
        assertEquals(before.width.toDouble(), whole.width * crop.width, 1.0)
        // Straight crops keep the colours exactly as they were, give or take the blend between pixels.
        val shades = whole.argb.map { it and 255 }
        assertTrue(before.argb.all { (it and 255) in shades.min() - 1..shades.max() + 1 })
        assertNotEquals(0, before.argb.size)
        assertNull(room.before("nothing", key))
    }

    @Test fun `before is the whole crooked photo when it was turned`() = runBlocking {
        val id = single()
        val photo = room.shelf[id]!!.photos.single()
        val turned = photo.recipe!!.copy(crop = Crop(0.1, 0.1, 0.8, 0.8, 9.0))
        room.shelf.change(id) { it.copy(photos = listOf(photo.copy(recipe = turned))) }
        val before = assertNotNull(room.before(id, photo.photo))
        val whole = library.entries.getValue(1).sighting!!.picture
        assertEquals(whole.width to whole.height, before.width to before.height)
        assertContentEquals(whole.argb, before.argb)
    }

    @Test fun `up close it is the developed photo that is on screen`() = runBlocking {
        eyes.faces = listOf(Box(0.76, 0.72, 0.2, 0.25))
        val id = single()
        val key = room.shelf[id]!!.photos.single().photo
        val close = assertNotNull(room.closeUp(id, key)).picture()
        val preview = previews.kept.getValue(key)
        assertEquals(preview.width to preview.height, close.width to close.height)
        assertContentEquals(preview.argb, close.argb)
        assertNull(room.closeUp("nothing", key))
    }
}
