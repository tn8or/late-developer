package dk.latedeveloper.photos

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Shader
import android.media.MediaScannerConnection
import android.os.Build
import android.os.ParcelFileDescriptor
import android.provider.MediaStore
import android.provider.MediaStore.Images.Media
import androidx.exifinterface.media.ExifInterface
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.rules.ExternalResource
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.random.Random

/**
 * Photos the test draws, in a folder of their own that is removed again. Only runs on an emulator:
 * a real phone has real photos, and a test has no business there.
 */
class DrawnPhotos : ExternalResource() {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context: Context = instrumentation.targetContext
    private val scratch = File(context.getExternalFilesDir(null), "drawn")
    private val made = mutableListOf<String>()

    override fun before() {
        assumeTrue("Not an emulator", Build.HARDWARE in listOf("ranchu", "goldfish"))
        scratch.mkdirs()
    }

    override fun after() {
        // Exactly the files made here, by name, and the copies this app made and owns.
        for (name in made) {
            shell("rm $CAMERA/$name.jpg")
            scan(name)
        }
        for (copy in find("${Media.RELATIVE_PATH} = '${PhoneAlbum.FOLDER}' AND ${Media.OWNER_PACKAGE_NAME} = '${context.packageName}'")) {
            context.contentResolver.delete(PhoneLibrary.uri(copy.id), null, null)
        }
        // This test app's own storage.
        File(context.filesDir, "darkroom").deleteRecursively()
        File(context.noBackupFilesDir, "previews").deleteRecursively()
        File(context.noBackupFilesDir, "handed").deleteRecursively()
        File(context.cacheDir, "export").deleteRecursively()
        scratch.deleteRecursively()
    }

    private fun shell(command: String): String =
        ParcelFileDescriptor.AutoCloseInputStream(instrumentation.uiAutomation.executeShellCommand(command)).bufferedReader().use { it.readText() }

    private fun scan(name: String) {
        val done = CountDownLatch(1)
        MediaScannerConnection.scanFile(context, arrayOf("/storage/emulated/0/DCIM/$FOLDER/$name.jpg"), arrayOf("image/jpeg")) { _, _ -> done.countDown() }
        assertTrue("$name was not scanned", done.await(30, TimeUnit.SECONDS))
    }

    /** Puts a photo in the library the way a camera would, so this app doesn't own it. Returns its number. */
    fun shoot(
        name: String, picture: Bitmap, taken: String, place: Pair<Double, Double>? = null,
        orientation: Int = ExifInterface.ORIENTATION_NORMAL, video: ByteArray? = null,
    ): Long = shoot(name, ByteArrayOutputStream().also { picture.compress(Bitmap.CompressFormat.JPEG, 92, it) }.toByteArray(), taken, place, orientation, video)

    /** The same with a finished JPEG, whose picture isn't touched. With a [video] it is a Motion Photo, taken 1.25 seconds into it. */
    fun shoot(
        name: String, jpeg: ByteArray, taken: String, place: Pair<Double, Double>? = null,
        orientation: Int = ExifInterface.ORIENTATION_NORMAL, video: ByteArray? = null,
    ): Long {
        val file = File(scratch, "$name.jpg")
        file.writeBytes(jpeg)
        ExifInterface(file).apply {
            setAttribute(ExifInterface.TAG_DATETIME_ORIGINAL, taken)
            setAttribute(ExifInterface.TAG_OFFSET_TIME_ORIGINAL, "+02:00")
            setAttribute(ExifInterface.TAG_MAKE, "Drawn")
            setAttribute(ExifInterface.TAG_MODEL, "By hand")
            setAttribute(ExifInterface.TAG_ORIENTATION, orientation.toString())
            place?.let { setLatLong(it.first, it.second) }
            video?.let { setAttribute(ExifInterface.TAG_XMP, motionPhoto(it.size)) }
            saveAttributes()
        }
        video?.let(file::appendBytes)
        return put(name, file)
    }

    /** As if the user had tapped the heart in a gallery app. */
    fun like(id: Long) = shell("content update --uri ${PhoneLibrary.uri(id)} --bind is_favorite:i:1")

    /** A file that only calls itself a photo. */
    fun fake(name: String): Long = put(name, File(scratch, "$name.jpg").apply { writeText("not a photo") })

    private fun put(name: String, file: File): Long {
        made += name
        shell("mkdir -p $CAMERA")
        shell("cp ${file.path} $CAMERA/$name.jpg")
        scan(name)
        return find("${Media.DISPLAY_NAME} = '$name.jpg'").single().id
    }

    class Row(val id: Long, val taken: Long, val album: String)

    fun find(where: String): List<Row> {
        val rows = mutableListOf<Row>()
        context.contentResolver.query(
            Media.getContentUri(MediaStore.VOLUME_EXTERNAL), arrayOf(Media._ID, Media.DATE_TAKEN, Media.BUCKET_DISPLAY_NAME), where, null, null,
        )!!.use { while (it.moveToNext()) rows += Row(it.getLong(0), it.getLong(1), it.getString(2)) }
        return rows
    }

    companion object {
        private const val FOLDER = "LateDeveloperTest"
        private const val CAMERA = "/sdcard/DCIM/$FOLDER"

        private fun motionPhoto(length: Int) = """
            <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"><rdf:Description rdf:about=""
              xmlns:GCamera="http://ns.google.com/photos/1.0/camera/" xmlns:Container="http://ns.google.com/photos/1.0/container/"
              xmlns:Item="http://ns.google.com/photos/1.0/container/item/"
              GCamera:MotionPhoto="1" GCamera:MotionPhotoVersion="1" GCamera:MotionPhotoPresentationTimestampUs="1250000"><Container:Directory><rdf:Seq>
              <rdf:li rdf:parseType="Resource"><Container:Item Item:Mime="image/jpeg" Item:Semantic="Primary"/></rdf:li>
              <rdf:li rdf:parseType="Resource"><Container:Item Item:Mime="video/mp4" Item:Semantic="MotionPhoto" Item:Length="$length"/></rdf:li>
            </rdf:Seq></Container:Directory></rdf:Description></rdf:RDF></x:xmpmeta>""".trimIndent()

        fun landscape(seed: Int, width: Int = 1600, height: Int = 1200): Bitmap {
            val random = Random(seed)
            val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(bitmap)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG)
            val hue = random.nextInt(300).toFloat()
            paint.shader = LinearGradient(0f, 0f, 0f, height * 0.7f, Color.HSVToColor(floatArrayOf(hue, 0.5f, 0.6f)), Color.HSVToColor(floatArrayOf(hue + 40, 0.3f, 0.9f)), Shader.TileMode.CLAMP)
            canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), paint)
            paint.shader = null
            paint.color = Color.rgb(250, 230, 180)
            canvas.drawCircle(width * random.nextFloat(), height * 0.3f * random.nextFloat() + 80, width / 18f, paint)
            repeat(9) {
                paint.color = Color.HSVToColor(floatArrayOf((hue + 90 + it * 8) % 360, 0.35f, 0.5f - it * 0.04f))
                canvas.drawCircle(width * random.nextFloat(), height * (0.95f + it * 0.05f), height * (0.2f + 0.3f * random.nextFloat()), paint)
            }
            return bitmap
        }
    }
}
