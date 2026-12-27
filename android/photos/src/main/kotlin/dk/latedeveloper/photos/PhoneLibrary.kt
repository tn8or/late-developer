package dk.latedeveloper.photos

import android.Manifest.permission.ACCESS_MEDIA_LOCATION
import android.Manifest.permission.READ_EXTERNAL_STORAGE
import android.Manifest.permission.READ_MEDIA_IMAGES
import android.Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED
import android.content.ContentResolver
import android.content.ContentUris
import android.content.Context
import android.content.pm.PackageManager.PERMISSION_GRANTED
import android.graphics.Bitmap
import android.graphics.ColorSpace
import android.graphics.ImageDecoder
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.ParcelFileDescriptor
import android.provider.MediaStore
import android.provider.MediaStore.Images.Media
import androidx.exifinterface.media.ExifInterface
import dk.latedeveloper.darkroom.Library
import dk.latedeveloper.darkroom.LibraryPhoto
import dk.latedeveloper.darkroom.MotionPhoto
import dk.latedeveloper.darkroom.Sighting
import dk.latedeveloper.darkroom.VideoFrame
import dk.latedeveloper.rules.Picture
import dk.latedeveloper.rules.Shaken
import dk.latedeveloper.rules.shrunk
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.ByteArrayInputStream
import java.io.File
import java.io.IOException
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeParseException
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.roundToInt
import kotlin.math.roundToLong

/**
 * The photos taken with the phone, or moved to it from another camera: what is in DCIM. Chat pictures and downloads are left alone,
 * unless one is shared to the app. Then the app keeps a private copy, out of any backup, with a number below zero.
 */
class PhoneLibrary(private val context: Context) : Library {
    private val resolver = context.contentResolver
    private val handedFolder = File(context.noBackupFilesDir, "handed")
    private val handing = Mutex()

    /** Makes the private copy of what another app shared, one at a time. Null if it can't be fetched. */
    suspend fun hand(uri: Uri): LibraryPhoto? = handing.withLock { withContext(Dispatchers.IO) { copy(uri) } }

    private fun copy(uri: Uri): LibraryPhoto? {
        if (uri.scheme != ContentResolver.SCHEME_CONTENT) return null
        handedFolder.mkdirs()
        val next = File(handedFolder, "next")
        return try {
            (resolver.openInputStream(uri) ?: return null).use { from -> next.outputStream().use { from.copyTo(it) } }
            // The number is the time it came in.
            val number = generateSequence(System.currentTimeMillis()) { it + 1 }.first { !handedFile(-it).exists() }
            if (next.renameTo(handedFile(-number))) handedPhoto(-number) else null
        } catch (_: IOException) {
            null
        } catch (_: RuntimeException) {
            // The other app decides what goes wrong here.
            null
        } finally {
            next.delete()
        }
    }

    override suspend fun handed(): List<LibraryPhoto> = withContext(Dispatchers.IO) {
        handedFolder.list().orEmpty().mapNotNull { it.toLongOrNull() }.mapNotNull { handedPhoto(-it) }
    }

    override suspend fun letGo(mediaId: Long) {
        if (mediaId < 0) withContext(Dispatchers.IO) { handedFile(mediaId).delete() }
    }

    private fun handedFile(mediaId: Long) = File(handedFolder, "${-mediaId}")

    private fun handedPhoto(mediaId: Long): LibraryPhoto? = handedFile(mediaId).takeIf { it.exists() }?.let {
        LibraryPhoto(mediaId, modified = it.lastModified() / 1000, size = it.length(), addedAt = -mediaId / 1000, isScreenshot = false)
    }

    override suspend fun photos(): List<LibraryPhoto>? = if (hasAccess(context)) query(null) else null

    override suspend fun photo(mediaId: Long): LibraryPhoto? = when {
        mediaId < 0 -> withContext(Dispatchers.IO) { handedPhoto(mediaId) }
        hasAccess(context) -> query(mediaId).firstOrNull()
        else -> null
    }

    private suspend fun query(mediaId: Long?): List<LibraryPhoto> = withContext(Dispatchers.IO) {
        val found = mutableListOf<LibraryPhoto>()
        var where = "${Media.RELATIVE_PATH} LIKE 'DCIM/%' AND ${Media.SIZE} > 0 AND ${Media.MIME_TYPE} != 'image/gif'"
        if (mediaId != null) where += " AND ${Media._ID} = $mediaId"
        resolver.query(
            COLLECTION, arrayOf(Media._ID, Media.DATE_MODIFIED, Media.SIZE, Media.DATE_ADDED, Media.RELATIVE_PATH),
            where, null, null,
        )?.use { rows ->
            while (rows.moveToNext()) found += LibraryPhoto(
                mediaId = rows.getLong(0), modified = rows.getLong(1), size = rows.getLong(2), addedAt = rows.getLong(3),
                isScreenshot = rows.getString(4).contains("screenshot", ignoreCase = true),
            )
        }
        found
    }

    override suspend fun look(photo: LibraryPhoto): Sighting? = withContext(Dispatchers.IO) {
        val picture = picture(photo, LOOK_AT) ?: return@withContext null
        val exif = exif(photo.mediaId)
        val taken = exif?.taken()
        val place = exif?.latLong
        Sighting(
            takenLocal = taken?.toEpochSecond(ZoneOffset.UTC),
            offset = taken?.let { exif.offset() ?: ZoneId.systemDefault().rules.getOffset(it) }?.totalSeconds ?: 0,
            camera = listOfNotNull(exif?.getAttribute(ExifInterface.TAG_MAKE), exif?.getAttribute(ExifInterface.TAG_MODEL)).joinToString(" "),
            latitude = place?.get(0), longitude = place?.get(1), picture = picture,
        )
    }

    override suspend fun picture(photo: LibraryPhoto, longest: Int): Picture? = withContext(Dispatchers.IO) {
        open(photo.mediaId) { width, height -> longest.toDouble() / max(width, height) }
    }

    override suspend fun frames(photo: LibraryPhoto, longest: Int, see: (VideoFrame) -> Unit) = withContext(Dispatchers.IO) {
        video(photo.mediaId) { video, photoAt ->
            val length = (video.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0) / 1000.0
            val middle = photoAt ?: (length / 2)
            for (number in 0 until (length * FRAMES_PER_SECOND).toInt()) {
                ensureActive()
                val seconds = number.toDouble() / FRAMES_PER_SECOND
                if (abs(seconds - middle) > REACH) continue
                see(VideoFrame(seconds, seconds - middle, video.at(seconds)?.shrunk(longest) ?: continue))
            }
        }
        Unit
    }

    override suspend fun frame(photo: LibraryPhoto, seconds: Double): Picture? = withContext(Dispatchers.IO) {
        video(photo.mediaId) { video, _ -> video.at(seconds) }
    }

    /** Upright, and exactly the frame shown at that time. */
    private fun MediaMetadataRetriever.at(seconds: Double): Picture? {
        val bitmap = getFrameAtTime((seconds * 1e6).roundToLong(), MediaMetadataRetriever.OPTION_CLOSEST) ?: return null
        return bitmap.toPicture().also { bitmap.recycle() }
    }

    /** Null if the photo has no video, or it can't be read. [use] gets the video, and when in it the photo was taken, if known. */
    private suspend fun <T> video(mediaId: Long, use: suspend (MediaMetadataRetriever, Double?) -> T): T? = try {
        open(mediaId)?.use { file ->
            val (_, found) = motionPhoto(mediaId) ?: return@use null
            val video = MediaMetadataRetriever()
            try {
                video.setDataSource(file.fileDescriptor, found.start.toLong(), found.length.toLong())
                use(video, found.photoAt)
            } finally {
                video.release()
            }
        }
    } catch (e: CancellationException) {
        throw e
    } catch (_: IOException) {
        null
    } catch (_: RuntimeException) {
        // What the retriever throws at a video it can't read.
        null
    }

    /** Copies the video in a Motion Photo to [file]. Null if the photo has none. */
    internal fun copyVideo(mediaId: Long, file: File): MotionPhoto? {
        val (bytes, found) = motionPhoto(mediaId) ?: return null
        file.outputStream().use { it.write(bytes, found.start, found.length) }
        return found
    }

    private fun motionPhoto(mediaId: Long): Pair<ByteArray, MotionPhoto>? {
        val bytes = open(mediaId)?.use { file ->
            if (file.statSize in 1..LARGEST) ParcelFileDescriptor.AutoCloseInputStream(file).readBytes() else null
        } ?: return null
        val xmp = ExifInterface(ByteArrayInputStream(bytes)).getAttributeBytes(ExifInterface.TAG_XMP)?.decodeToString()
        return MotionPhoto.find(bytes, xmp)?.let { bytes to it }
    }

    private fun open(mediaId: Long): ParcelFileDescriptor? =
        if (mediaId < 0) ParcelFileDescriptor.open(handedFile(mediaId), ParcelFileDescriptor.MODE_READ_ONLY) else resolver.openFileDescriptor(uri(mediaId), "r")

    /** The whole photo, or as much of it as [mostPixels] allows. */
    internal fun fullPicture(mediaId: Long, mostPixels: Long): FullPicture? {
        val bitmap = decode(mediaId, keepWide = true) { width, height -> Math.sqrt(mostPixels / (width.toDouble() * height)) } ?: return null
        try {
            val isWide = bitmap.colorSpace == ColorSpace.get(ColorSpace.Named.DISPLAY_P3)
            // Pixels are always handed out as ordinary colours. Calling them that keeps the numbers as they are.
            if (isWide) bitmap.setColorSpace(ColorSpace.get(ColorSpace.Named.SRGB))
            return FullPicture(bitmap.toPicture(), isWide, if (Build.VERSION.SDK_INT >= 34) HdrLayer.of(bitmap) else null)
        } finally {
            bitmap.recycle()
        }
    }

    /** If the user has marked it as a favourite, as far as Android knows. Some gallery apps keep that to themselves. */
    internal fun isFavourite(mediaId: Long): Boolean = mediaId >= 0 && try {
        resolver.query(uri(mediaId), arrayOf(Media.IS_FAVORITE), null, null, null)?.use { it.moveToFirst() && it.getInt(0) == 1 } == true
    } catch (_: SecurityException) {
        false
    }

    /** Turned the right way up and in ordinary colours. [scale] is never used to enlarge. */
    private fun open(mediaId: Long, scale: (width: Int, height: Int) -> Double): Picture? =
        decode(mediaId, keepWide = false, scale)?.let { bitmap -> bitmap.toPicture().also { bitmap.recycle() } }

    /** With [keepWide] a photo with more colours than ordinary keeps them. */
    private fun decode(mediaId: Long, keepWide: Boolean, scale: (width: Int, height: Int) -> Double): Bitmap? =
        try {
            val source = if (mediaId < 0) ImageDecoder.createSource(handedFile(mediaId)) else ImageDecoder.createSource(resolver, uri(mediaId))
            ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
                decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                val isWide = keepWide && info.colorSpace?.isWideGamut == true
                decoder.setTargetColorSpace(ColorSpace.get(if (isWide) ColorSpace.Named.DISPLAY_P3 else ColorSpace.Named.SRGB))
                val share = scale(info.size.width, info.size.height)
                if (share < 1) decoder.setTargetSize(
                    (info.size.width * share).roundToInt().coerceAtLeast(1), (info.size.height * share).roundToInt().coerceAtLeast(1))
            }
        } catch (_: IOException) {
            null
        } catch (_: SecurityException) {
            null
        }

    /** Null if the file has nothing to say, or can't be opened. */
    internal fun exif(mediaId: Long): ExifInterface? = try {
        if (mediaId < 0) ExifInterface(handedFile(mediaId)) else {
            val uri = uri(mediaId)
            val whole = if (context.checkSelfPermission(ACCESS_MEDIA_LOCATION) == PERMISSION_GRANTED) MediaStore.setRequireOriginal(uri) else uri
            resolver.openInputStream(whole)?.use(::ExifInterface)
        }
    } catch (_: IOException) {
        null
    } catch (_: SecurityException) {
        null
    } catch (_: UnsupportedOperationException) {
        null
    }

    companion object {
        internal val COLLECTION: Uri = Media.getContentUri(MediaStore.VOLUME_EXTERNAL)
        private const val LOOK_AT = Shaken.READ_AT
        /** Enough to catch a still moment, and few enough to look at one by one. */
        private const val FRAMES_PER_SECOND = 12
        /** Seconds from the photo. Further away the phone is often on its way up or down. */
        private const val REACH = 1.5
        /** Bytes. The file is held in memory while the video is found. */
        private const val LARGEST = 64L shl 20

        fun uri(mediaId: Long): Uri = ContentUris.withAppendedId(COLLECTION, mediaId)

        /** What to ask the user for. */
        val permissions: List<String> = when {
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE -> listOf(READ_MEDIA_IMAGES, READ_MEDIA_VISUAL_USER_SELECTED, ACCESS_MEDIA_LOCATION)
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU -> listOf(READ_MEDIA_IMAGES, ACCESS_MEDIA_LOCATION)
            else -> listOf(READ_EXTERNAL_STORAGE, ACCESS_MEDIA_LOCATION)
        }

        /** To all photos, or to those the user chose. */
        fun hasAccess(context: Context): Boolean =
            permissions.any { it != ACCESS_MEDIA_LOCATION && context.checkSelfPermission(it) == PERMISSION_GRANTED }
    }
}

/** An original at full size. [isWide] says that its numbers are Display P3 colours. */
internal class FullPicture(val picture: Picture, val isWide: Boolean, val hdr: HdrLayer?)

private val EXIF_TIME: DateTimeFormatter = DateTimeFormatter.ofPattern("yyyy:MM:dd HH:mm:ss")

internal fun LocalDateTime.toExif(): String = format(EXIF_TIME)

private fun ExifInterface.taken(): LocalDateTime? = try {
    getAttribute(ExifInterface.TAG_DATETIME_ORIGINAL)?.let { LocalDateTime.parse(it.trim(), EXIF_TIME) }
} catch (_: DateTimeParseException) {
    null
}

private fun ExifInterface.offset(): ZoneOffset? =
    getAttribute(ExifInterface.TAG_OFFSET_TIME_ORIGINAL)?.let { runCatching { ZoneOffset.of(it.trim()) }.getOrNull() }

fun Bitmap.toPicture(): Picture {
    val pixels = IntArray(width * height)
    getPixels(pixels, 0, width, 0, 0, width, height)
    return Picture(width, height, pixels)
}

fun Picture.toBitmap(): Bitmap = Bitmap.createBitmap(argb, width, height, Bitmap.Config.ARGB_8888)
