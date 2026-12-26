package dk.latedeveloper.photos

import android.content.Context
import dk.latedeveloper.darkroom.Darkroom
import dk.latedeveloper.rules.Moment
import java.io.File
import java.time.Instant
import java.time.ZoneId
import kotlin.random.Random
import kotlin.random.nextULong

/** The darkroom on this phone. The app keeps one for as long as it lives. */
class PhoneDarkroom(context: Context) {
    val library = PhoneLibrary(context)
    val previews = PhonePreviews(File(context.noBackupFilesDir, "previews"))
    val room = Darkroom(
        library, ModelEyes(context), PhoneAlbum(context, library), previews,
        folder = File(context.filesDir, "darkroom"),
        clock = { Instant.now().let { Moment(it.epochSecond, ZoneId.systemDefault().rules.getOffset(it).totalSeconds) } },
        seed = { Random.nextULong() },
    )
}
