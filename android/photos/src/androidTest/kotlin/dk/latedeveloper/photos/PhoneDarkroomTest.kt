package dk.latedeveloper.photos

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ColorSpace
import android.graphics.Gainmap
import android.graphics.ImageDecoder
import android.media.MediaMetadataRetriever
import android.provider.MediaStore.Images.Media
import android.util.Log
import androidx.exifinterface.media.ExifInterface
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.rule.GrantPermissionRule
import dk.latedeveloper.darkroom.LibraryPhoto
import dk.latedeveloper.darkroom.MotionPhoto
import dk.latedeveloper.darkroom.Thing
import dk.latedeveloper.darkroom.VideoFrame
import dk.latedeveloper.photos.DrawnPhotos.Companion.landscape
import dk.latedeveloper.rules.Balance
import dk.latedeveloper.rules.Crop
import dk.latedeveloper.rules.Picture
import dk.latedeveloper.rules.Recipe
import dk.latedeveloper.rules.Renderer
import dk.latedeveloper.rules.State
import dk.latedeveloper.rules.Style
import dk.latedeveloper.rules.StyleName
import dk.latedeveloper.rules.Touch
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.RuleChain
import org.junit.runner.RunWith
import java.io.ByteArrayInputStream
import java.io.File
import java.nio.ByteBuffer
import java.security.MessageDigest
import kotlin.system.measureTimeMillis

/** From pick to saved copy on a real Android. */
@RunWith(AndroidJUnit4::class)
class PhoneDarkroomTest {
    private val drawn = DrawnPhotos()
    @get:Rule val rules: RuleChain = RuleChain.outerRule(GrantPermissionRule.grant(*PhoneLibrary.permissions.toTypedArray())).around(drawn)

    private val context = InstrumentationRegistry.getInstrumentation().targetContext

    private fun copies() = drawn.find("${Media.RELATIVE_PATH} = '${PhoneAlbum.FOLDER}'")

    private fun sha(id: Long) = context.contentResolver.openInputStream(PhoneLibrary.uri(id))!!.use {
        MessageDigest.getInstance("SHA-256").digest(it.readBytes()).joinToString("") { byte -> "%02x".format(byte) }
    }

    @Test fun fromPickToSavedCopy() = runBlocking {
        val ids = (1..8).map { drawn.shoot("late-developer-test-$it", landscape(it), "2025:0$it:12 18:30:00", 55.0 + it to 9.0) }
        val darkroom = PhoneDarkroom(context)
        darkroom.room.run()

        val waiting = darkroom.room.shelf.all.value
        assertEquals(8, waiting.sumOf { it.photos.size })
        assertTrue(waiting.all { item -> item.photos.all { it.recipe != null && darkroom.previews.has(it.photo) } })

        val shown = darkroom.room.show(waiting.first().id)!!
        val key = shown.photos.first().photo
        val original = darkroom.room.original(key)!!
        assertTrue(original.mediaId in ids)
        val before = sha(original.mediaId)
        Log.i(TAG, "RECIPE ${shown.photos.first().recipe}")
        note("before", darkroom.library.picture(original, 400)!!.toBitmap())
        note("after", BitmapFactory.decodeFile(darkroom.previews.file(key).path))

        darkroom.room.decide(shown.id, setOf(key))
        darkroom.room.saveKept()
        darkroom.room.saveKept()
        assertEquals(State.SAVED, darkroom.room.shelf[shown.id]!!.state)

        val copy = copies().single()
        assertEquals("Late Developer", copy.album)
        assertEquals("the copy sits next to the original", drawn.find("${Media._ID} = ${original.mediaId}").single().taken, copy.taken)
        val place = darkroom.library.exif(copy.id)!!.latLong
        assertNotNull("the copy has a place", place)
        assertEquals(darkroom.library.exif(original.mediaId)!!.latLong!![0], place!![0], 0.0001)
        assertEquals("the original is untouched", before, sha(original.mediaId))
        assertEquals("the copy is not a new photo to develop", 8, darkroom.library.photos()!!.size)
    }

    @Test fun aSidewaysPhotoIsTurned() = runBlocking {
        val id = drawn.shoot("late-developer-test-sideways", landscape(3, 800, 600), "2025:05:05 12:00:00", orientation = ExifInterface.ORIENTATION_ROTATE_90)
        val library = PhoneLibrary(context)
        val picture = library.picture(library.photo(id)!!, 400)!!
        assertEquals(300 to 400, picture.width to picture.height)
    }

    @Test fun aBrokenFileIsPassedOver() = runBlocking {
        drawn.shoot("late-developer-test-fine", landscape(1), "2025:01:01 12:00:00")
        val broken = drawn.fake("late-developer-test-broken")
        val darkroom = PhoneDarkroom(context)
        assertNull(darkroom.library.photo(broken)?.let { darkroom.library.picture(it, 400) })
        darkroom.room.run()
        assertEquals(1, darkroom.room.shelf.all.value.size)
    }

    @Test fun photosSharedAtTheSameTimeAreNotMixedUp() = runBlocking {
        val library = PhoneLibrary(context)
        val uris = (1..6).map { PhoneLibrary.uri(drawn.shoot("late-developer-test-shared-$it", landscape(it), "2025:0$it:12 18:30:00")) }
        val handed = uris.map { async(Dispatchers.Default) { library.hand(it)!! } }.awaitAll()
        for ((uri, photo) in uris.zip(handed)) {
            val shared = context.contentResolver.openInputStream(uri)!!.use { it.readBytes() }
            assertTrue("$uri", shared.contentEquals(File(context.noBackupFilesDir, "handed/${-photo.mediaId}").readBytes()))
        }
        assertEquals(6, library.handed().size)
    }

    @Test fun aLargePhotoKeepsItsSize() = runBlocking {
        val id = drawn.shoot("late-developer-test-large", landscape(7, 4080, 3060), "2025:07:01 12:00:00")
        val library = PhoneLibrary(context)
        val recipe = Recipe(balance = Balance(0.2, 0.1, 1.0, 1.0, 1.0), style = StyleName.WARM.style)
        val photo = library.photo(id)!!
        Log.i(TAG, "TIME saving 12 megapixels: ${measureTimeMillis { PhoneAlbum(context, library).save(photo, recipe, "large", depth = null) }} ms, " +
            "memory ${Runtime.getRuntime().maxMemory() shr 20} MB")
        val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        context.contentResolver.openInputStream(PhoneLibrary.uri(copies().single().id))!!.use { BitmapFactory.decodeStream(it, null, size) }
        assertEquals(4080 to 3060, size.outWidth to size.outHeight)
    }

    @Test fun aCopyCanBeTakenAwayAgainAndNothingElse() = runBlocking {
        val id = drawn.shoot("late-developer-test-regret", landscape(4), "2025:07:01 12:00:00")
        val library = PhoneLibrary(context)
        val recipe = Recipe(balance = Balance(0.2, 0.1, 1.0, 1.0, 1.0), style = StyleName.WARM.style)
        val before = sha(id)
        val album = PhoneAlbum(context, library)
        for (name in listOf("regret", "keep")) album.save(library.photo(id)!!, recipe, name, depth = null)
        assertEquals(2, copies().size)
        album.remove("regret")
        album.remove("regret")
        val left = copies().single()
        assertTrue(context.contentResolver.query(PhoneLibrary.uri(left.id), arrayOf(Media.DISPLAY_NAME), null, null)!!.use { it.moveToFirst(); it.getString(0) }.contains("keep"))
        assertEquals("the original is untouched", before, sha(id))
    }

    /** The video is black for a second and then white. */
    @Test fun aMotionPhotoShowsItsMoments() = runBlocking {
        val video = InstrumentationRegistry.getInstrumentation().context.assets.open("video.mp4").use { it.readBytes() }
        val library = PhoneLibrary(context)
        val photo = library.photo(drawn.shoot("late-developer-test-motion", landscape(4), "2025:04:01 12:00:00", video = video))!!
        val frames = mutableListOf<VideoFrame>()
        library.frames(photo, 160) { frames += it }
        fun light(picture: Picture) = picture.argb[picture.argb.size / 2] and 255
        assertTrue("${frames.size}", frames.size in 20..24)
        assertTrue(frames.all { it.picture.width == 160 && (light(it.picture) > 128) == (it.seconds >= 1) && it.fromPhoto == it.seconds - 1.25 })
        assertEquals(320 to 240, library.frame(photo, 1.5)!!.let { it.width to it.height })

        val recipe = Recipe(balance = Balance.none, style = StyleName.WARM.style, moment = 1.5)
        PhoneAlbum(context, library).save(photo, recipe, "motion", depth = null)
        assertEquals(320, library.picture(library.photo(copies().single().id) ?: LibraryPhoto(copies().single().id, 0, 0, 0, false), 400)!!.width)

        val still = library.photo(drawn.shoot("late-developer-test-still", landscape(4), "2025:04:02 12:00:00"))!!
        library.frames(still, 160) { throw AssertionError("an ordinary photo has no video") }
        assertNull(library.frame(still, 1.0))
    }

    /** The video is stored on its side. Upright it is 240 by 320, red in the upper half and blue in the lower, with sound. */
    @Test fun theCopyOfAMotionPhotoIsOneToo() = runBlocking {
        val video = InstrumentationRegistry.getInstrumentation().context.assets.open("upright.mp4").use { it.readBytes() }
        val library = PhoneLibrary(context)
        val photo = library.photo(drawn.shoot("late-developer-test-moving", landscape(4, 600, 800), "2025:04:03 12:00:00", video = video))!!
        val before = sha(photo.mediaId)
        // The upper three quarters.
        val recipe = Recipe(balance = Balance.none, style = Style.none, crop = Crop(0.0, 0.0, 1.0, 0.75, 0.0))
        val album = PhoneAlbum(context, library)
        Log.i(TAG, "TIME saving a second of video: ${measureTimeMillis { album.save(photo, recipe, "moving", depth = null) }} ms")
        album.save(photo, recipe, "moving", depth = null)
        val copy = copies().single().id
        assertEquals("the original is untouched", before, sha(photo.mediaId))
        assertEquals("with the ending that gallery apps look for", copy, drawn.find("${Media.DISPLAY_NAME} = 'Late Developer moving MP.jpg'").single().id)

        val file = File(context.cacheDir, "copy.mp4")
        try {
            assertEquals("the photo's place in the video", 1.25, library.copyVideo(copy, file)!!.photoAt)
            MediaMetadataRetriever().use { moving ->
                moving.setDataSource(file.path)
                fun note(key: Int) = moving.extractMetadata(key)
                assertEquals("240 240 0", listOf(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH, MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT, MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION).joinToString(" ") { note(it) ?: "0" })
                assertEquals("30", note(MediaMetadataRetriever.METADATA_KEY_VIDEO_FRAME_COUNT))
                assertEquals("yes", note(MediaMetadataRetriever.METADATA_KEY_HAS_AUDIO))
                assertEquals(1000.0, note(MediaMetadataRetriever.METADATA_KEY_DURATION)!!.toDouble(), 100.0)
                val frame = moving.getFrameAtTime(500_000, MediaMetadataRetriever.OPTION_CLOSEST)!!
                val upper = frame.getPixel(120, 80)
                val lower = frame.getPixel(120, 220)
                assertTrue("red above: ${Integer.toHexString(upper)}", Color.red(upper) > 220 && Color.green(upper) < 40 && Color.blue(upper) < 40)
                assertTrue("blue below: ${Integer.toHexString(lower)}", Color.blue(lower) > 220 && Color.green(lower) < 40 && Color.red(lower) < 40)
            }
            album.save(photo, recipe.copy(moment = 0.5), "moment", depth = null)
            assertEquals("the moment that was used", 0.5, library.copyVideo(copies().single { it.id != copy }.id, file)!!.photoAt)
        } finally {
            file.delete()
        }
    }

    /** Strong red in Display P3, bright in the left half, and a favourite. */
    @Test fun theCopyKeepsColoursHdrAndFavourite() = runBlocking {
        val wide = Bitmap.createBitmap(800, 600, Bitmap.Config.ARGB_8888, false, ColorSpace.get(ColorSpace.Named.DISPLAY_P3))
        wide.eraseColor(Color.pack(0.9f, 0.1f, 0.1f, 1f, wide.colorSpace!!))
        val glow = Bitmap.createBitmap(200, 150, Bitmap.Config.ARGB_8888)
        Canvas(glow).apply { drawColor(Color.BLACK); clipRect(0, 0, 100, 150); drawColor(Color.WHITE) }
        wide.gainmap = Gainmap(glow).apply { setRatioMax(4f, 4f, 4f); displayRatioForFullHdr = 4f }
        val id = drawn.shoot("late-developer-test-wide", wide, "2025:07:02 12:00:00")
        drawn.like(id)
        val library = PhoneLibrary(context)
        assertTrue("the original is a favourite", library.isFavourite(id))

        // The right three quarters, so the glow ends a third of the way in.
        val recipe = Recipe(balance = Balance.none, style = Style.none, crop = Crop(0.25, 0.0, 0.75, 1.0, 0.0))
        PhoneAlbum(context, library).save(library.photo(id)!!, recipe, "wide", depth = null)
        val copy = copies().single().id
        assertTrue("the copy is a favourite", library.isFavourite(copy))
        val saved = ImageDecoder.decodeBitmap(ImageDecoder.createSource(context.contentResolver, PhoneLibrary.uri(copy))) { decoder, _, _ ->
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
        }
        assertEquals(600 to 600, saved.width to saved.height)
        assertTrue("${saved.colorSpace}", saved.colorSpace!!.isWideGamut)
        val red = saved.getColor(300, 300).convert(ColorSpace.get(ColorSpace.Named.DISPLAY_P3))
        assertEquals("$red", 0.9f, red.red(), 0.03f)
        assertEquals("$red", 0.1f, red.green(), 0.03f)

        val layer = saved.gainmap!!
        assertEquals(4f, layer.ratioMax[0], 0.05f)
        fun glow(x: Double) = layer.gainmapContents.let { it.getPixel((it.width * x).toInt(), it.height / 2) }
            .let { if (layer.gainmapContents.config == Bitmap.Config.ALPHA_8) Color.alpha(it) else Color.red(it) }
        assertTrue("${glow(0.2)} ${glow(0.5)}", glow(0.2) > 230 && glow(0.5) < 25)

        // A video behind it doesn't get in the way of the glow.
        val file = context.contentResolver.openInputStream(PhoneLibrary.uri(copy))!!.use { it.readBytes() }
        val video = InstrumentationRegistry.getInstrumentation().context.assets.open("upright.mp4").use { it.readBytes() }
        val moving = MotionPhoto.join(file, video, photoAt = 0.5)
        val xmp = ExifInterface(ByteArrayInputStream(moving)).getAttributeBytes(ExifInterface.TAG_XMP)!!.decodeToString()
        assertEquals(xmp, moving.size - video.size, MotionPhoto.find(moving, xmp)!!.start)
        assertTrue(ImageDecoder.decodeBitmap(ImageDecoder.createSource(ByteBuffer.wrap(moving))).hasGainmap())
    }

    /** The astronaut sits in front of a flag and a model of the shuttle. */
    @Test fun aBackgroundIsBlurred() {
        val portrait = InstrumentationRegistry.getInstrumentation().context.assets.open("portrait.jpg").use { BitmapFactory.decodeStream(it) }.toPicture()
        val depth = ModelEyes(context).use { it.depth(portrait)!! }
        val face = depth.at(0.44, 0.22)
        val shuttle = depth.at(0.85, 0.1)
        assertTrue("face $face, shuttle $shuttle", face > shuttle + 0.15)
        val recipe = Recipe(balance = Balance.none, style = StyleName.MUTED.style, touch = Touch(Touch.BOKEH, strength = 0.02, focus = face))
        val sharp = Renderer(portrait, recipe).picture()
        var blurred: Picture
        Log.i(TAG, "TIME blurring: ${measureTimeMillis { blurred = Renderer(portrait, recipe, depth).picture() }} ms")
        note("blurred", blurred.toBitmap())
        fun changed(x: IntRange, y: IntRange) = y.sumOf { row -> x.count { sharp.argb[row * 512 + it] != blurred.argb[row * 512 + it] } }
        assertEquals("the face stays as it is", 0, changed(205..245, 95..135))
        assertTrue("the background doesn't", changed(420..500, 20..100) > 3000)
    }

    @Test fun theModelsAnswer() {
        ModelEyes(context).use { eyes ->
            val picture = landscape(5).toPicture()
            val score = eyes.score(picture)
            assertTrue("$score", score in 1.0..10.0)
            assertEquals("faces in a landscape", 0, eyes.faces(picture).size)
            for ((name, work) in listOf<Pair<String, () -> Any>>("score" to { eyes.score(picture) }, "faces" to { eyes.faces(picture) }, "things" to { eyes.things(picture) }, "depth" to { eyes.depth(picture)!! })) {
                Log.i(TAG, "TIME $name: ${measureTimeMillis { repeat(5) { work() } } / 5} ms")
            }
        }
    }

    /** The whole portrait is square. The upper part is wide, so it also shows that the padding is taken off again. */
    @Test fun theModelsFindAPerson() {
        val whole = InstrumentationRegistry.getInstrumentation().context.assets.open("portrait.jpg").use { BitmapFactory.decodeStream(it) }
        ModelEyes(context).use { eyes ->
            for (height in listOf(512, 340)) {
                val picture = Bitmap.createBitmap(whole, 0, 0, 512, height).toPicture()
                val face = eyes.faces(picture).single()
                Log.i(TAG, "PORTRAIT $height: face $face, things ${eyes.things(picture)}, score ${eyes.score(picture)}")
                // Eyes and mouth are inside, and it is no larger than a head.
                assertTrue("$face", face.x < 0.38 && face.right > 0.51 && face.y < 95.0 / height && face.bottom > 150.0 / height)
                assertTrue("$face", face.width < 0.35 && face.height < 220.0 / height)
                val person = eyes.things(picture).filter { it.kind == Thing.PERSON }.maxBy { it.sureness }.box
                assertTrue("$person", person.x < 0.15 && person.right > 0.6 && person.y < 0.15 && person.bottom > 0.9)
            }
        }
    }
}
