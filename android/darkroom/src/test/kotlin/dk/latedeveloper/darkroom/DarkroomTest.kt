package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.Box
import dk.latedeveloper.rules.DAY
import dk.latedeveloper.rules.Depth
import dk.latedeveloper.rules.Kind
import dk.latedeveloper.rules.Language
import dk.latedeveloper.rules.Moment
import dk.latedeveloper.rules.Picture
import dk.latedeveloper.rules.RecipeJson
import dk.latedeveloper.rules.State
import dk.latedeveloper.rules.Suggestion
import dk.latedeveloper.rules.Touch
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import java.io.File
import kotlin.io.path.createTempDirectory
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class DarkroomTest {
    private val folder = createTempDirectory().toFile()
    private val library = FakeLibrary()
    private val eyes = FakeEyes()
    private val album = FakeAlbum()
    private val previews = FakePreviews()
    private var now = NOW
    @AfterTest fun clean() { folder.deleteRecursively() }

    private fun darkroom() = Darkroom(library, eyes, album, previews, folder, clock = { Moment(now, 0) }, seed = { 7uL })
    private fun buffer() = Shelf(File(folder, "buffer")).all.value

    private fun scattered(count: Int, from: Long = 1) {
        for (i in 0 until count) library.add(from + i, NOW - (400 + i * 9) * DAY)
    }

    @Test fun `goes from library to buffer`() = runBlocking {
        scattered(40)
        darkroom().run()
        val waiting = buffer()
        assertEquals(14, waiting.size)
        assertTrue(waiting.all { it.isReady(now) && it.photos.all { p -> p.recipe != null && previews.has(p.photo) } })
        assertEquals(waiting.sumOf { it.photos.size }, waiting.flatMap { it.photos }.map { it.photo }.distinct().size)
    }

    @Test fun `each photo is only looked at once`() = runBlocking {
        scattered(20)
        darkroom().run()
        darkroom().run()
        assertEquals(20, library.looks)
    }

    @Test fun `a photo of a screen is left out and not tried again`() = runBlocking {
        scattered(3)
        library.add(100, NOW - 500 * DAY, shade = 90)
        val screen = library.scene(100, 90)
        var tries = 0
        eyes.thingsIn = { if (it.argb.contentEquals(screen.argb)) { tries++; listOf(Thing(62, Box(0.1, 0.1, 0.8, 0.8), 0.9)) } else emptyList() }
        darkroom().run()
        assertEquals(3, buffer().size)
        now += 400 * DAY
        darkroom().run()
        assertEquals(1, tries)
        assertTrue(buffer().flatMap { it.photos }.none { darkroom().original(it.photo)?.mediaId == 100L })
    }

    @Test fun `a photo of a screen that the user asks for is developed`() = runBlocking {
        eyes.thingsIn = { listOf(Thing(62, Box(0.0, 0.0, 1.0, 1.0), 0.9)) }
        assertEquals(1, darkroom().ask(library.hand(1, NOW))!!.item.photos.size)
    }

    @Test fun `screenshots and photos that can't be opened are never suggested`() = runBlocking {
        scattered(3)
        library.add(100, NOW - 500 * DAY, screenshot = true, shade = 90)
        library.add(101, NOW - 510 * DAY, shade = 90, opens = false)
        library.entries[102] = FakeLibrary.Entry(LibraryPhoto(102, 1, 1, NOW, false), null)
        darkroom().run()
        assertEquals(3, buffer().size)
        assertEquals(setOf(1L, 2L, 3L), buffer().map { darkroom().original(it.photos.single().photo)!!.mediaId }.toSet())
    }

    @Test fun `of two photos of the same thing the sharp one is suggested`() = runBlocking {
        fun picture(steps: Int, shade: Int) = drawn(512, 384) { x, y ->
            grey((0 until steps).sumOf { ((x + 2 * it) / 12 * 31 + (y + it) / 12 * 17) * 2654435 ushr 8 and 127 } / steps + shade)
        }
        // Without a look at how shaken they are, the brighter ones would win.
        for (i in 0L until 30) {
            library.add(1 + i, NOW - (100 + i * 9) * DAY)
            library.entries[1 + i]!!.sighting = Sighting(NOW - (100 + i * 9) * DAY, 0, "Pixel", null, null, picture(if (i < 15) 16 else 1, if (i < 15) 90 else 20))
        }
        darkroom().run()
        val suggested = buffer().map { darkroom().original(it.photos.single().photo)!!.mediaId }
        assertEquals(14, suggested.size)
        assertTrue(suggested.all { it > 15 }, "$suggested")
    }

    @Test fun `a photo looked at before shaken photos were told apart is looked at again, and its suggestion stays`() = runBlocking {
        scattered(5)
        darkroom().run()
        val before = buffer()
        val looked = File(folder, "looked.jsonl")
        looked.writeText(looked.readText().replace(Regex(""","shaken":[^,}]+"""), ""))
        darkroom().run()
        assertEquals(10, library.looks)
        assertEquals(before, buffer())
    }

    @Test fun `a photo that can't be read the second time keeps what is known, and is tried again`() = runBlocking {
        scattered(1)
        darkroom().run()
        val looked = File(folder, "looked.jsonl")
        looked.writeText(looked.readText().replace(Regex(""","shaken":[^,}]+"""), ""))
        val entry = library.entries.getValue(1)
        val sighting = entry.sighting
        entry.sighting = null
        darkroom().run()
        assertTrue(LookBook(looked).all.single().let { !it.isBroken && it.shaken == null })
        entry.sighting = sighting
        darkroom().run()
        assertNotNull(LookBook(looked).all.single().shaken)
        assertEquals(3, library.looks)
    }

    @Test fun `without access to photos nothing is thrown away`() = runBlocking {
        scattered(5)
        darkroom().run()
        library.access = false
        darkroom().run()
        assertEquals(5, buffer().size)
        assertEquals(5, previews.kept.size)
    }

    @Test fun `a trip becomes a series with one look and at most one extra touch`() = runBlocking {
        for (i in 0L until 30) library.add(1 + i, NOW - (100 + i * 5) * DAY, place = 55.68 to 12.57)
        for (i in 0L until 12) library.add(100 + i, NOW - 60 * DAY + i * 7_200, place = 38.72 to -9.14, shade = 60)
        darkroom().run()
        val trip = buffer().single { it.kind == Kind.TRIP }
        assertTrue(trip.photos.size >= 3)
        assertEquals(1, trip.photos.map { it.recipe!!.style.name }.distinct().size)
        assertTrue(trip.photos.count { it.recipe!!.touch != null } <= 1)
    }

    @Test fun `a trip keeps its colours when the user likes black and white`() = runBlocking {
        library.hasColour = true
        for (i in 0L until 30) library.add(1 + i, NOW - (100 + i * 5) * DAY, place = 55.68 to 12.57)
        for (i in 0L until 12) library.add(100 + i, NOW - 60 * DAY + i * 7_200, place = 38.72 to -9.14, shade = 60)
        val taste = listOf("muted", "vivid", "warm", "cool").associate { "style.$it" to -0.3 } + ("style.mono" to 0.3)
        Notes(File(folder, "notes.json")).change { it.copy(taste = taste) }
        darkroom().run()
        val styles = buffer().single { it.kind == Kind.TRIP }.photos.map { it.recipe!!.style.name }
        assertEquals((styles.size / 4).coerceAtLeast(1), styles.count { it == "mono" }, "$styles")
        assertEquals(2, styles.distinct().size, "$styles")
    }

    @Test fun `a photo kept during a trip is in its series too, and isn't saved twice`() = runBlocking {
        for (i in 0L until 30) library.add(1 + i, NOW - (100 + i * 5) * DAY, place = 55.68 to 12.57)
        for (i in 0L until 12) library.add(100 + i, NOW - 3 * DAY + i * 7_200, place = 38.72 to -9.14, shade = 60)
        val room = darkroom().apply { run() }
        assertTrue(buffer().none { it.kind == Kind.TRIP })
        // Every other photo was shown on its own while the trip went on.
        val shown = (100L until 112 step 2).map { LookBook(File(folder, "looked.jsonl"))[it]!!.key }
        for (item in buffer()) room.shelf.remove(item.id)
        for (key in shown) room.shelf.add(Suggestion.new("alone-$key", Kind.SINGLE, listOf(key), now, "test"))
        room.run()
        for (key in shown) { room.show("alone-$key"); room.decide("alone-$key", setOf(key)) }
        room.saveKept()
        val before = album.saved.size
        assertEquals(shown.size, before)

        now += 20 * DAY
        for (item in buffer()) if (item.state == State.WAITING) room.shelf.remove(item.id)   // makes room
        room.run()
        val trip = buffer().single { it.kind == Kind.TRIP }
        val again = trip.photos.filter { it.photo in shown }
        assertTrue(again.isNotEmpty() && again.size < trip.photos.size)
        for (photo in again) assertEquals(room.shelf["alone-${photo.photo}"]!!.photos.single().recipe, photo.recipe)
        room.show(trip.id)
        room.decide(trip.id, trip.photos.map { it.photo }.toSet())
        room.saveKept()
        assertEquals(State.SAVED, room.shelf[trip.id]!!.state)
        assertEquals(before + trip.photos.size - again.size, album.saved.size)
    }

    @Test fun `a long trip gives more than a handful`() = runBlocking {
        for (i in 0L until 30) library.add(1 + i, NOW - (100 + i * 5) * DAY, place = 55.68 to 12.57)
        for (i in 0L until 48) library.add(100 + i, NOW - 60 * DAY + i * 10_800, place = 38.72 to -9.14, shade = 60)
        darkroom().run()
        assertTrue(buffer().single { it.kind == Kind.TRIP }.photos.size > 7)
    }

    @Test fun `another phone's photos from home stay out of the trip`() = runBlocking {
        for (i in 0L until 30) library.add(1 + i, NOW - (100 + i * 5) * DAY, place = 55.68 to 12.57, camera = if (i % 2 == 0L) "Pixel" else "Galaxy")
        for (i in 0L until 12) library.add(100 + i, NOW - 60 * DAY + i * 7_200, place = 38.72 to -9.14, shade = 40)
        // Taken in between, and the better photos. They don't say where.
        for (i in 0L until 12) library.add(200 + i, NOW - 60 * DAY + 3_600 + i * 7_200, shade = 80, camera = "Galaxy")
        val room = darkroom().apply { run() }
        val trip = buffer().single { it.kind == Kind.TRIP }
        assertTrue(trip.photos.all { room.original(it.photo)!!.mediaId in 100L until 200 })
    }

    /** A cat in the middle, with a garden far behind it. */
    private fun cat() {
        eyes.things = listOf(Thing(15, Box(0.3, 0.35, 0.4, 0.5), 0.9))
        eyes.depth = Depth(80, 60, FloatArray(80 * 60) { i -> if (i % 80 in 24..55 && i / 80 in 21..50) 1f else i / 80 * 0.4f / 60 })
        val untidy = drawn(120, 90) { x, y -> grey(if ((x / 3 + y / 3) % 2 == 0) 90 else 150) }
        library.entries[1] = FakeLibrary.Entry(LibraryPhoto(1, 1, 1, NOW, false), Sighting(NOW - 400 * DAY, 0, "Pixel", null, null, untidy))
    }

    @Test fun `a blurred background is in the saved copy too`() = runBlocking {
        cat()
        val room = darkroom().apply { run() }
        val item = room.show(buffer().single().id)!!
        assertEquals(Touch.BOKEH, item.photos.single().recipe!!.touch?.kind)
        room.decide(item.id, setOf(item.photos.single().photo))
        eyes.depth.let { depth -> eyes.depth = null; room.saveKept(); assertEquals(0, album.saved.size, "not without the blur"); eyes.depth = depth }
        room.saveKept()
        assertEquals(listOf(eyes.depth), album.depths)
    }

    @Test fun `without depth a photo is developed without an extra`() = runBlocking {
        cat()
        eyes.depth = null
        darkroom().run()
        assertNull(buffer().single().photos.single().recipe!!.touch)
    }

    @Test fun `keeping saves a copy once and clears the preview`() = runBlocking {
        scattered(5)
        val room = darkroom().apply { run() }
        val item = room.show(buffer().first().id)!!
        val photo = item.photos.single().photo
        room.decide(item.id, setOf(photo))
        room.saveKept()
        room.saveKept()
        assertEquals(1, album.saved.size)
        assertEquals(State.SAVED, buffer().single { it.id == item.id }.state)
        room.run()
        assertTrue(!previews.has(photo))
    }

    @Test fun `a copy that can't be saved is tried again on the next run`() = runBlocking {
        scattered(5)
        val room = darkroom().apply { run() }
        val item = room.show(buffer().first().id)!!
        room.decide(item.id, item.photos.map { it.photo }.toSet())
        album.works = false
        room.saveKept()
        assertEquals(State.KEPT, buffer().single { it.id == item.id }.state)
        album.works = true
        darkroom().run()
        assertEquals(State.SAVED, buffer().single { it.id == item.id }.state)
    }

    @Test fun `what is kept moves the taste, and a rejected photo stays away`() = runBlocking {
        scattered(5)
        val room = darkroom().apply { run() }
        val item = room.show(buffer().first().id)!!
        val style = item.photos.single().recipe!!.style.name
        room.decide(item.id, emptySet())
        val taste = Notes(File(folder, "notes.json")).current.taste
        assertTrue(taste.getValue("style.$style") < 0 && taste.getValue("kind.single") < 0 && taste.keys.any { it.startsWith("reason.") })
        room.run()
        assertEquals(1, buffer().count { s -> s.photos.any { it.photo == item.photos.single().photo } })
    }

    @Test fun `a rejection is taken back with the same recipe`() = runBlocking {
        scattered(5)
        val room = darkroom().apply { run() }
        val item = room.show(buffer().first().id)!!
        room.decide(item.id, emptySet())
        val back = assertNotNull(room.putBack(item.id))
        assertEquals(State.SHOWN, back.state)
        assertEquals(item.photos.single().recipe!!.crop, back.photos.single().recipe!!.crop)
        assertTrue(previews.has(back.photos.single().photo))
    }

    @Test fun `a photo edited since is developed again, and a deleted one disappears`() = runBlocking {
        scattered(5)
        val room = darkroom().apply { run() }
        val (edited, deleted) = buffer().take(2)
        val editedId = room.original(edited.photos.single().photo)!!.mediaId
        val deletedId = room.original(deleted.photos.single().photo)!!.mediaId
        library.entries.getValue(editedId).apply {
            photo = photo.copy(modified = 2)
            sighting = Sighting(sighting!!.takenLocal, 0, "Pixel", null, null, drawn(120, 90) { x, _ -> grey(x / 4) })
        }
        library.entries.remove(deletedId)
        darkroom().run()
        val after = buffer()
        assertNull(after.find { it.id == deleted.id })
        val again = after.single { it.id == edited.id }
        assertNotEquals(edited.photos.single().recipe!!.balance, again.photos.single().recipe!!.balance)
    }

    @Test fun `an ignored suggestion expires and makes room`() = runBlocking {
        scattered(5)
        val room = darkroom().apply { run() }
        val item = room.show(buffer().first().id)!!
        now += 31 * DAY
        darkroom().run()
        assertEquals(State.EXPIRED, buffer().single { it.id == item.id }.state)
        assertTrue(!previews.has(item.photos.single().photo))
    }

    @Test fun `a run that is stopped carries on where it was`() = runBlocking {
        scattered(40)
        var stops = 0
        while (buffer().size < 14 && stops < 200) {
            val run = launch(kotlinx.coroutines.Dispatchers.Default) { darkroom().run() }
            kotlinx.coroutines.delay(60)
            run.cancelAndJoin()
            stops++
        }
        darkroom().run()
        assertEquals(40, library.entries.size)
        assertEquals(14, buffer().size)
        assertTrue(buffer().all { it.isReady(now) })
    }

    @Test fun `after a move to a new phone the photos are found again`() = runBlocking {
        scattered(5)
        darkroom().run()
        val before = buffer().map { it.photos.single().photo }.toSet()
        File(folder, "looked.jsonl").delete()
        // Android numbers them anew.
        val old = library.entries.values.toList()
        library.entries.clear()
        old.forEach { it.photo = it.photo.copy(mediaId = it.photo.mediaId + 1_000); library.entries[it.photo.mediaId] = it }
        // Recompressed on the way, so one spot comes out brighter than its neighbour.
        fun changed(old: Picture) = drawn(120, 90) { x, y -> if (x in 40..52 && y < 11) grey(if (Look.of(old) shr 60 and 1uL == 1uL) 0 else 255) else old.argb[y * 120 + x] }
        library.entries.values.forEach { e -> e.sighting = e.sighting!!.let { s ->
            Sighting(s.takenLocal, 0, "Pixel", null, null, changed(s.picture)) } }
        darkroom().run()
        assertEquals(before, buffer().map { it.photos.single().photo }.toSet())
    }

    @Test fun `tells about one thing a day, and never twice about the same`() = runBlocking {
        scattered(5)
        now = NOW - NOW % DAY + 12 * 3_600
        val room = darkroom().apply { run() }
        assertEquals("Found one from", assertNotNull(room.tell(Language.ENGLISH)).title.take(14))
        assertNull(room.tell(Language.ENGLISH))
        now += DAY
        assertNull(room.tell(Language.ENGLISH), "nobody has looked yet")
        val opened = room.next()!!
        room.show(opened.id)
        room.decide(opened.id, emptySet())
        assertNull(room.tell(Language.ENGLISH), "the next one is still drying")
        assertTrue(room.isDrying)
        assertNull(room.next())
        assertTrue(room.line().isNotEmpty())
        assertTrue(room.line().none { it.suggestion.id == opened.id || it.clarity >= 1 })
        now += DAY
        assertNotNull(room.tell(Language.ENGLISH))
        now += DAY + 11 * 3_600
        val next = room.next()!!
        room.show(next.id)
        room.decide(next.id, emptySet())
        assertNull(room.tell(Language.ENGLISH), "it is eleven at night")
    }

    @Test fun `a photo taken since last time goes first, also when enough is waiting`() = runBlocking {
        scattered(60)
        val room = darkroom().apply { run() }
        assertEquals(14, buffer().size)
        val first = room.next()!!
        room.show(first.id)
        room.decide(first.id, emptySet())
        room.run()
        assertEquals(14, room.shelf.all.value.count { it.state == State.WAITING })

        for (i in 1L..3) library.add(200 + i, now + i * 3_600, shade = 40)
        now += DAY
        room.run()
        assertEquals(15, room.shelf.all.value.count { it.state == State.WAITING }, "one of the new ones is enough")
        fun id() = runBlocking { room.original(room.next()!!.photos.single().photo) }!!.mediaId
        assertTrue(id() in 201..203)
        room.next()!!.let { room.show(it.id); room.decide(it.id, emptySet()) }
        room.run()
        now += DAY
        assertTrue(id() < 200, "nothing new since then, so back to the older ones")
    }

    @Test fun `the crop can be undone and put back`() = runBlocking {
        scattered(5)
        // A small subject off to the side is worth a crop.
        eyes.faces = listOf(Box(0.76, 0.72, 0.2, 0.25))
        val fresh = Darkroom(library, eyes, album, previews, File(folder, "other"), clock = { Moment(now, 0) }, seed = { 7uL }).apply { run() }
        val item = fresh.show(fresh.shelf.all.value.first().id)!!
        val photo = item.photos.single()
        val crop = assertNotNull(photo.recipe!!.crop)
        fresh.crop(item.id, photo.photo, on = false)
        val whole = fresh.shelf[item.id]!!
        assertNull(whole.photos.single().recipe!!.crop)
        assertEquals(State.SHOWN, whole.state)
        assertEquals(120, previews.kept.getValue(photo.photo).width)
        fresh.crop(item.id, photo.photo, on = true)
        assertEquals(crop, fresh.shelf[item.id]!!.photos.single().recipe!!.crop)
    }

    @Test fun `says what it did on the way`() = runBlocking {
        scattered(5)
        val steps = mutableListOf<Darkroom.Step>()
        darkroom().run(steps::add)
        assertEquals(5, steps.count { it == Darkroom.Step.LOOKED })
        assertEquals(5, steps.count { it == Darkroom.Step.DEVELOPED })
    }

    @Test fun `photos that look almost the same get a copy each`() = runBlocking {
        // A burst: the same picture, a few hours apart, so the keys end alike.
        for (i in 0L until 30) library.add(1 + i, NOW - (100 + i * 5) * DAY, place = 55.68 to 12.57)
        for (i in 0L until 12) library.add(100 + i, NOW - 60 * DAY + i * 7_200, place = 38.72 to -9.14, shade = 60)
        darkroom().run()
        val trip = buffer().single { it.kind == Kind.TRIP }
        val alike = trip.photos.map { it.copy(photo = it.photo.substringBeforeLast("-") + "-00000000deadbeef") }
        val looked = File(folder, "looked.jsonl")
        looked.writeText(trip.photos.indices.fold(looked.readText()) { text, i -> text.replace(trip.photos[i].photo, alike[i].photo) })
        File(folder, "buffer/${trip.id}.json").writeText(RecipeJson.encode(trip.copy(photos = alike)))
        val again = darkroom()
        again.show(trip.id)
        again.decide(trip.id, alike.map { it.photo }.toSet())
        again.saveKept()
        assertEquals(alike.size, album.saved.map { it.second }.distinct().size)
    }

    @Test fun `an empty library throws nothing away`() = runBlocking {
        scattered(5)
        val room = darkroom().apply { run() }
        val before = library.entries.toMap()
        library.entries.clear()
        room.run()
        assertEquals(5, buffer().size)
        library.entries += before
        room.run()
        assertEquals(5, library.looks)
    }

    @Test fun `a kept photo that is out of sight for a while is saved when it is back`() = runBlocking {
        scattered(5)
        val room = darkroom().apply { run() }
        val item = room.show(buffer().first().id)!!
        val photo = item.photos.single().photo
        val id = room.original(photo)!!.mediaId
        room.decide(item.id, setOf(photo))
        val hidden = library.entries.remove(id)!!
        room.run()
        assertEquals(State.KEPT, buffer().single { it.id == item.id }.state)
        library.entries[id] = hidden
        room.run()
        room.run()
        assertEquals(State.SAVED, buffer().single { it.id == item.id }.state)
        assertEquals(listOf(id), album.saved.map { it.first })
    }

    @Test fun `a kept photo whose original never comes back is given up`() = runBlocking {
        scattered(5)
        val room = darkroom().apply { run() }
        val item = room.show(buffer().first().id)!!
        val photo = item.photos.single().photo
        val id = room.original(photo)!!.mediaId
        room.decide(item.id, setOf(photo))
        library.entries.remove(id)
        now += 31 * DAY
        room.run()
        assertTrue(buffer().none { it.id == item.id })
    }
}
