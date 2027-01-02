package dk.latedeveloper.photos

import android.content.Context
import android.os.Build
import dk.latedeveloper.darkroom.AddressBook
import dk.latedeveloper.darkroom.Choice
import dk.latedeveloper.darkroom.Darkroom
import dk.latedeveloper.darkroom.Mail
import dk.latedeveloper.darkroom.Problems
import dk.latedeveloper.rules.ErrorReport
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
    private val folder = File(context.filesDir, "darkroom")
    val choice = Choice(File(folder, "freedom"))
    private val eyes = ModelEyes(context)
    /** Faces and names never leave the phone, so they are left out of backups. */
    val people = AddressBook(File(context.noBackupFilesDir, "people"))
    val room = Darkroom(
        library, eyes, PhoneAlbum(context, library), previews,
        folder = folder,
        clock = { Instant.now().let { Moment(it.epochSecond, ZoneId.systemDefault().rules.getOffset(it).totalSeconds) } },
        seed = { Random.nextULong() },
        freedom = { choice.current },
        people = people,
        recogniser = { PhoneRecogniser(context, eyes) },
        problems = Problems(File(context.noBackupFilesDir, "problem.json")) { text ->
            val app = context.packageManager.getPackageInfo(context.packageName, 0)
            ErrorReport.of(
                text, model = "${Build.MANUFACTURER} ${Build.MODEL}", system = Build.VERSION.RELEASE,
                app = app.versionName?.let(Mail::version) ?: "0.0", build = "${app.longVersionCode}",
            )
        },
    )
}
