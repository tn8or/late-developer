package dk.latedeveloper.app

import android.Manifest
import android.graphics.BitmapFactory
import android.os.ParcelFileDescriptor
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.rule.GrantPermissionRule
import dk.latedeveloper.log.WakeRun
import dk.latedeveloper.log.WakeSource
import dk.latedeveloper.photos.DrawnPhotos
import dk.latedeveloper.photos.DrawnPhotos.Companion.landscape
import dk.latedeveloper.photos.PhoneLibrary
import dk.latedeveloper.rules.Kind
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.RuleChain
import org.junit.runner.RunWith

/**
 * The pictures for the store, see design/screenshots/README.md. The app finds, develops and saves the demo photos
 * by itself, and every page is reached by tapping, so the pictures can't promise more than the app does.
 *
 * Only runs when asked: am instrument -e screenshots 1
 */
@RunWith(AndroidJUnit4::class)
class StoreScreenshots {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val app = instrumentation.targetContext.applicationContext as LateDeveloperApp
    private val library = DrawnPhotos()
    private val compose = createEmptyComposeRule()
    private val permissions = PhoneLibrary.permissions + Manifest.permission.POST_NOTIFICATIONS

    @get:Rule val rules: RuleChain = RuleChain.outerRule(GrantPermissionRule.grant(*permissions.toTypedArray())).around(library).around(compose)

    @Before fun onlyWhenAsked() = assumeTrue("Not asked for", InstrumentationRegistry.getArguments().getString("screenshots") == "1")

    @Test fun takeThem() {
        shell("mkdir -p $FOLDER")
        shoot("before", "2017:06:03 17:20:00", null)
        runBlocking { app.darkroom.room.run() }

        ActivityScenario.launch(MainActivity::class.java).use {
            waitFor("Have a look")
            take("01-found")
            tap("Have a look")
            waitFor("After")
            take("02-before-and-after")
            tap("Keep it")
            waitFor("Saved.")
            take("06-saved")
            tap("Back to the darkroom")
            waitFor("Nothing worth waking you for.")

            // A day at the beach is a trip only for someone who lives somewhere else.
            for (day in 1..3) library.shoot("home-$day", landscape(day), "2017:03:0$day 12:00:00", 57.05 to 9.92)
            for ((i, name) in listOf("beacon", "beach", "truck", "steps", "boat").withIndex()) {
                shoot(name, "2017:04:14 1${i + 1}:30:00", 56.95 to 8.37)
            }
            findTheTrip()

            waitFor("Found that trip", substring = true)
            take("03-trip")
            tap("Have a look")
            waitFor("After")
            tap("Keep it")
            waitFor("2 of 3")
            take("04-one-by-one", settle = 5_000)
        }
    }

    /** Works as on a charger, until the trip is in the buffer and nothing is before it. */
    private fun findTheTrip() = runBlocking {
        val run = WakeRun(app.log, WakeSource.CHARGING, 30 * 60_000L, state = app.phone::current)
        val work = CoroutineScope(Dispatchers.Default).launch { app.develop(run) }
        waitFor("Don’t open the door.")
        take("05-working", settle = 0)
        work.cancelAndJoin()

        val shelf = app.darkroom.room.shelf
        // Chance decides whether a single photo or a series is picked next.
        repeat(10) {
            app.darkroom.room.run()
            val trip = shelf.all.value.find { it.kind == Kind.TRIP }
            for (other in shelf.all.value) if (other.id != trip?.id) shelf.remove(other.id)
            if (trip != null) return@runBlocking
        }
        error("No trip was found")
    }

    private fun shoot(name: String, taken: String, place: Pair<Double, Double>?) {
        val photo = instrumentation.context.assets.open("$name.jpg").use(BitmapFactory::decodeStream)
        library.shoot(name, photo, taken, place)
    }

    private fun waitFor(text: String, substring: Boolean = false) =
        compose.waitUntil("\"$text\"", 120_000) { compose.onAllNodes(hasText(text, substring)).fetchSemanticsNodes().isNotEmpty() }

    private fun tap(text: String) = compose.onNodeWithText(text).performClick()

    /** The whole screen with its status bar, which only the shell can take in full size. */
    private fun take(name: String, settle: Long = 1_500) {
        compose.waitForIdle()
        Thread.sleep(settle)
        shell("screencap -p $FOLDER/$name.png")
    }

    private fun shell(command: String): String =
        ParcelFileDescriptor.AutoCloseInputStream(instrumentation.uiAutomation.executeShellCommand(command)).bufferedReader().use { it.readText() }

    private companion object {
        const val FOLDER = "/data/local/tmp/screenshots"
    }
}
