package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.Box
import dk.latedeveloper.rules.DAY
import dk.latedeveloper.rules.Depth
import dk.latedeveloper.rules.Freedom
import dk.latedeveloper.rules.Moment
import dk.latedeveloper.rules.Picture
import dk.latedeveloper.rules.SeededRandom
import dk.latedeveloper.rules.Shaken
import dk.latedeveloper.rules.Touch
import kotlinx.coroutines.runBlocking
import java.io.File
import kotlin.io.path.createTempDirectory
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** A shaken photo with a sharp moment in its video. */
class SharperTest {
    private val folder = createTempDirectory().toFile()
    private val library = FakeLibrary()
    private val previews = FakePreviews()
    private var freedom = Freedom.STEADY
    @AfterTest fun clean() { folder.deleteRecursively() }

    private val eyes = FakeEyes()
    private fun darkroom() = Darkroom(library, eyes, FakeAlbum(), previews, folder, { Moment(NOW, 0) }, { 7uL }, { freedom })
    private fun buffer() = Shelf(File(folder, "buffer")).all.value

    private val shaken = blocks(smear = 24)
    private val sharp = blocks(smear = 1)

    private fun add(photo: Picture, video: List<VideoFrame>) {
        val taken = NOW - 400 * DAY
        library.entries[1] = FakeLibrary.Entry(LibraryPhoto(1, 1, 1, taken, false), Sighting(taken, 0, "Pixel", null, null, photo), video = video)
    }

    private val video = listOf(VideoFrame(1.0, -0.5, shaken), VideoFrame(1.25, -0.25, sharp), VideoFrame(2.5, 1.0, sharp))

    @Test fun `it is used on the second step only`() = runBlocking {
        assertTrue(Shaken.chance(shaken) > 0.5 && Shaken.chance(sharp) < 0.1, "${Shaken.chance(shaken)} ${Shaken.chance(sharp)}")
        add(shaken, video)
        darkroom().run()
        val item = buffer().single()
        assertEquals(1.25, item.photos.single().recipe!!.moment)
        assertEquals("steady", item.freedom)

        folder.deleteRecursively()
        freedom = Freedom.CLASSIC
        darkroom().run()
        assertNull(buffer().single().photos.single().recipe!!.moment)
        assertNull(buffer().single().freedom)
    }

    @Test fun `a sharp photo, and one without a video, stay as they are`() = runBlocking {
        for ((photo, frames) in listOf(sharp to video, shaken to emptyList())) {
            folder.deleteRecursively()
            add(photo, frames)
            darkroom().run()
            assertNull(buffer().single().photos.single().recipe!!.moment)
        }
    }

    @Test fun `a photo seen before is searched when the user goes further, and may come back`() = runBlocking {
        add(shaken, video)
        freedom = Freedom.CLASSIC
        val room = darkroom().apply { run() }
        val first = room.show(buffer().single().id)!!
        room.decide(first.id, emptySet())
        room.run()
        assertEquals(1 to 1, library.looks to buffer().size)

        freedom = Freedom.STEADY
        room.run()
        val again = assertNotNull(buffer().singleOrNull { it.id != first.id })
        assertEquals(1.25, again.photos.single().recipe!!.moment)
        assertEquals(2, library.looks)
        room.run()
        assertEquals(2 to 2, library.looks to buffer().size)
    }

    @Test fun `undoing the crop keeps the moment`() = runBlocking {
        add(shaken, video)
        val room = darkroom().apply { run() }
        val item = room.show(buffer().single().id)!!
        val key = item.photos.single().photo
        room.crop(item.id, key, on = false)
        val whole = previews.kept.getValue(key)
        assertEquals(sharp.width to sharp.height, whole.width to whole.height)
        assertTrue(Shaken.chance(whole) < 0.1)
        room.crop(item.id, key, on = true)
        assertEquals(item.photos.single().recipe, buffer().single().photos.single().recipe)
    }

    @Test fun `the background is blurred by the depth of the moment`() = runBlocking {
        val untidy = drawn(sharp.width, sharp.height) { x, y ->
            grey(((sharp.argb[y * sharp.width + x] and 255) + if ((x / 6 + y / 6) % 2 == 0) 20 else -20).coerceIn(0, 255))
        }
        add(shaken, listOf(VideoFrame(1.25, -0.25, untidy)))
        eyes.things = listOf(Thing(15, Box(0.3, 0.35, 0.4, 0.5), 0.9))
        eyes.depth = Depth(80, 60, FloatArray(80 * 60) { i -> if (i % 80 in 24..55 && i / 80 in 21..50) 1f else i / 80 * 0.4f / 60 })
        val room = darkroom().apply { run() }
        val item = room.show(buffer().single().id)!!
        val recipe = item.photos.single().recipe!!
        assertEquals(1.25 to Touch.BOKEH, recipe.moment to recipe.touch?.kind)
        room.crop(item.id, item.photos.single().photo, on = false)
        room.decide(item.id, setOf(item.photos.single().photo))
        room.saveKept()
        assertEquals(4, eyes.measured.size, "chosen, developed, without the crop and saved")
        assertTrue(eyes.measured.all { it.argb.contentEquals(untidy.argb) })
    }

    /** Overlapping blocks with clear edges. [smear] is how many pixels the camera moved sideways. */
    private fun blocks(smear: Int, width: Int = 512, height: Int = 384): Picture {
        val random = SeededRandom(7uL)
        val grey = IntArray(width * height) { 120 }
        repeat(300) {
            val left = random.nextIndex(width); val top = random.nextIndex(height); val light = random.nextIndex(220)
            val right = minOf(width, left + 10 + random.nextIndex(60)); val bottom = minOf(height, top + 10 + random.nextIndex(60))
            for (y in top until bottom) for (x in left until right) grey[y * width + x] = light
        }
        return drawn(width, height) { x, y ->
            val end = minOf(width, x + smear)
            grey((x until end).sumOf { grey[y * width + it] } / (end - x))
        }
    }
}
