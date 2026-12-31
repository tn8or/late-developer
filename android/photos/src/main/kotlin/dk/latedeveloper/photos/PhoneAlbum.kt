package dk.latedeveloper.photos

import android.content.ContentValues
import android.content.Context
import android.graphics.Bitmap
import android.graphics.ColorSpace
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.MediaStore
import android.provider.MediaStore.Images.Media
import androidx.exifinterface.media.ExifInterface
import dk.latedeveloper.darkroom.Album
import dk.latedeveloper.darkroom.LibraryPhoto
import dk.latedeveloper.darkroom.MotionPhoto
import dk.latedeveloper.rules.Depth
import dk.latedeveloper.rules.Recipe
import dk.latedeveloper.rules.Renderer
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.io.IOException
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId

/** Saves developed copies in "Late Developer", next to the original in time and place. The original is only ever read. */
class PhoneAlbum(private val context: Context, private val library: PhoneLibrary) : Album {
    private val resolver = context.contentResolver

    override suspend fun save(photo: LibraryPhoto, recipe: Recipe, name: String, depth: Depth?) {
        val fileName = fileName(name)
        val movingName = movingName(name)
        val (halfDone, finished) = copies(fileName, movingName).partition { it.isHalfDone }
        halfDone.forEach { resolver.delete(it.uri, null, null) }
        if (finished.isNotEmpty()) return

        val folder = File(context.cacheDir, "saving").apply { mkdirs() }
        val file = File(folder, fileName)
        try {
            draw(photo, recipe, depth, file)
            describe(photo, file)
            val isMoving = addVideo(photo, recipe, file)
            publish(file, if (isMoving) movingName else fileName, library.isFavourite(photo.mediaId))
        } catch (e: SecurityException) {
            throw IOException(e)
        } finally {
            file.delete()
        }
    }

    /** Android lets an app delete the files it made itself without asking the user. */
    override suspend fun remove(name: String) = withContext(Dispatchers.IO) {
        try {
            copies(fileName(name), movingName(name)).forEach { resolver.delete(it.uri, null, null) }
        } catch (e: SecurityException) {
            throw IOException(e)
        }
    }

    private fun fileName(name: String) = "Late Developer $name.jpg"
    /** Some gallery apps only look for a video if the name ends like this. */
    private fun movingName(name: String) = "Late Developer $name MP.jpg"

    /** [isHalfDone] if an interrupted run left it behind. */
    private class Found(val uri: Uri, val isHalfDone: Boolean)

    private fun copies(vararg fileNames: String): List<Found> {
        val found = mutableListOf<Found>()
        val query = Bundle().apply {
            putString(android.content.ContentResolver.QUERY_ARG_SQL_SELECTION, "${Media.RELATIVE_PATH} = ? AND ${Media.DISPLAY_NAME} IN (${fileNames.joinToString { "?" }})")
            putStringArray(android.content.ContentResolver.QUERY_ARG_SQL_SELECTION_ARGS, arrayOf(FOLDER, *fileNames))
            putInt(MediaStore.QUERY_ARG_MATCH_PENDING, MediaStore.MATCH_INCLUDE)
        }
        resolver.query(PhoneLibrary.COLLECTION, arrayOf(Media._ID, Media.IS_PENDING), query, null)?.use { rows ->
            while (rows.moveToNext()) found += Found(PhoneLibrary.uri(rows.getLong(0)), isHalfDone = rows.getInt(1) != 0)
        }
        return found
    }

    private suspend fun draw(photo: LibraryPhoto, recipe: Recipe, depth: Depth?, file: File) = withContext(Dispatchers.Default) {
        // The original is held as plain numbers, four bytes a pixel. A third of the memory leaves room for the rest of the app.
        val mostPixels = Runtime.getRuntime().maxMemory() / 3 / 4
        val moment = recipe.moment
        val original = if (moment != null) {
            val frame = library.frame(photo, moment) ?: throw IOException("The video can't be opened")
            // The original's HDR belongs to another moment than the frame.
            FullPicture(frame, isWide = false, hdr = null)
        } else try {
            library.fullPicture(photo.mediaId, mostPixels)
        } catch (_: OutOfMemoryError) {
            library.fullPicture(photo.mediaId, mostPixels / 3)
        } ?: throw IOException("The original can't be opened")

        val result = Renderer(original.picture, recipe, depth).draw()
        try {
            if (original.isWide) result.setColorSpace(ColorSpace.get(ColorSpace.Named.DISPLAY_P3))
            if (Build.VERSION.SDK_INT >= 34) original.hdr?.addTo(result, recipe)
            file.outputStream().use { if (!result.compress(Bitmap.CompressFormat.JPEG, 95, it)) throw IOException("The copy can't be written") }
        } finally {
            result.recycle()
        }
    }

    /** The date, the place, the camera and any text of the original. */
    private fun describe(photo: LibraryPhoto, file: File) {
        val from = library.exif(photo.mediaId)
        val to = ExifInterface(file)
        for (tag in COPIED) from?.getAttribute(tag)?.let { to.setAttribute(tag, it) }
        if (to.getAttribute(ExifInterface.TAG_DATETIME_ORIGINAL) == null) {
            to.setAttribute(ExifInterface.TAG_DATETIME_ORIGINAL, LocalDateTime.ofInstant(Instant.ofEpochSecond(photo.addedAt), ZoneId.systemDefault()).toExif())
        }
        to.setAttribute(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL.toString())
        to.setAttribute(ExifInterface.TAG_SOFTWARE, "Late Developer")
        to.saveAttributes()
    }

    /** The copy of a Motion Photo is one too. If its video can't be developed the copy isn't saved, so the video never goes missing unnoticed. */
    private suspend fun addVideo(photo: LibraryPhoto, recipe: Recipe, file: File): Boolean = withContext(Dispatchers.IO) {
        val original = File(file.parentFile, "original.mp4")
        val developed = File(file.parentFile, "developed.mp4")
        try {
            val found = library.copyVideo(photo.mediaId, original) ?: return@withContext false
            MotionVideo.develop(original, recipe, developed)
            file.writeBytes(MotionPhoto.join(file.readBytes(), developed.readBytes(), recipe.moment ?: found.photoAt))
            true
        } finally {
            original.delete()
            developed.delete()
        }
    }

    private suspend fun publish(file: File, fileName: String, isFavourite: Boolean) = withContext(Dispatchers.IO) {
        val uri = resolver.insert(Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY), ContentValues().apply {
            put(Media.DISPLAY_NAME, fileName)
            put(Media.MIME_TYPE, "image/jpeg")
            put(Media.RELATIVE_PATH, FOLDER)
            put(Media.IS_PENDING, 1)
            if (isFavourite) put(Media.IS_FAVORITE, 1)
        }) ?: throw IOException("No room in the photo library")
        try {
            (resolver.openOutputStream(uri) ?: throw IOException("The copy can't be written")).use { out -> file.inputStream().use { it.copyTo(out) } }
            resolver.update(uri, ContentValues().apply { put(Media.IS_PENDING, 0) }, null, null)
        } catch (e: IOException) {
            resolver.delete(uri, null, null)
            throw e
        }
    }

    companion object {
        /** Android shows the folder as an album with this name. */
        const val FOLDER = "Pictures/Late Developer/"

        private val COPIED = listOf(
            ExifInterface.TAG_DATETIME, ExifInterface.TAG_DATETIME_ORIGINAL, ExifInterface.TAG_DATETIME_DIGITIZED, ExifInterface.TAG_OFFSET_TIME,
            ExifInterface.TAG_OFFSET_TIME_ORIGINAL, ExifInterface.TAG_OFFSET_TIME_DIGITIZED, ExifInterface.TAG_SUBSEC_TIME, ExifInterface.TAG_SUBSEC_TIME_ORIGINAL,
            ExifInterface.TAG_SUBSEC_TIME_DIGITIZED,
            ExifInterface.TAG_IMAGE_DESCRIPTION, ExifInterface.TAG_USER_COMMENT, ExifInterface.TAG_ARTIST, ExifInterface.TAG_COPYRIGHT,
            ExifInterface.TAG_IMAGE_UNIQUE_ID,
            ExifInterface.TAG_GPS_LATITUDE, ExifInterface.TAG_GPS_LATITUDE_REF, ExifInterface.TAG_GPS_LONGITUDE, ExifInterface.TAG_GPS_LONGITUDE_REF,
            ExifInterface.TAG_GPS_ALTITUDE, ExifInterface.TAG_GPS_ALTITUDE_REF, ExifInterface.TAG_GPS_DATESTAMP, ExifInterface.TAG_GPS_TIMESTAMP,
            ExifInterface.TAG_GPS_IMG_DIRECTION, ExifInterface.TAG_GPS_IMG_DIRECTION_REF, ExifInterface.TAG_GPS_SPEED, ExifInterface.TAG_GPS_SPEED_REF,
            ExifInterface.TAG_GPS_H_POSITIONING_ERROR,
            ExifInterface.TAG_MAKE, ExifInterface.TAG_MODEL, ExifInterface.TAG_CAMERA_OWNER_NAME, ExifInterface.TAG_BODY_SERIAL_NUMBER,
            ExifInterface.TAG_LENS_MAKE, ExifInterface.TAG_LENS_MODEL, ExifInterface.TAG_LENS_SPECIFICATION, ExifInterface.TAG_LENS_SERIAL_NUMBER,
            ExifInterface.TAG_F_NUMBER, ExifInterface.TAG_EXPOSURE_TIME, ExifInterface.TAG_PHOTOGRAPHIC_SENSITIVITY, ExifInterface.TAG_SENSITIVITY_TYPE,
            ExifInterface.TAG_FOCAL_LENGTH, ExifInterface.TAG_FOCAL_LENGTH_IN_35MM_FILM, ExifInterface.TAG_APERTURE_VALUE, ExifInterface.TAG_MAX_APERTURE_VALUE,
            ExifInterface.TAG_SHUTTER_SPEED_VALUE, ExifInterface.TAG_BRIGHTNESS_VALUE,
            ExifInterface.TAG_EXPOSURE_BIAS_VALUE, ExifInterface.TAG_EXPOSURE_PROGRAM, ExifInterface.TAG_EXPOSURE_MODE, ExifInterface.TAG_METERING_MODE,
            ExifInterface.TAG_LIGHT_SOURCE, ExifInterface.TAG_FLASH, ExifInterface.TAG_WHITE_BALANCE, ExifInterface.TAG_DIGITAL_ZOOM_RATIO,
            ExifInterface.TAG_SUBJECT_DISTANCE, ExifInterface.TAG_SUBJECT_DISTANCE_RANGE, ExifInterface.TAG_SCENE_CAPTURE_TYPE,
        )
    }
}

/** The whole result. Only the bitmap is as large as that, and it is outside the memory that Android gives each app so little of. */
suspend fun Renderer.draw(): Bitmap {
    val result = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
    // Strips on every core. They touch different rows, so they can't get in each other's way.
    val strips = (0 until height step STRIP).toList()
    val workers = Runtime.getRuntime().availableProcessors().coerceIn(1, 4)
    try {
        coroutineScope {
            for (worker in 0 until workers) launch {
                for (i in strips.indices) if (i % workers == worker) {
                    ensureActive()
                    val first = strips[i]
                    val end = minOf(first + STRIP, height)
                    val rows = rows(first, end)
                    synchronized(result) { result.setPixels(rows, 0, width, 0, first, width, end - first) }
                }
            }
        }
    } catch (e: Throwable) {
        // Stopped or failed halfway. By now every worker is done with it.
        result.recycle()
        throw e
    }
    return result
}

private const val STRIP = 64
