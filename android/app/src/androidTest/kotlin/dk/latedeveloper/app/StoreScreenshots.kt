package dk.latedeveloper.app

import android.Manifest
import android.graphics.Bitmap
import android.graphics.Color
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.view.accessibility.AccessibilityNodeInfo
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.rule.GrantPermissionRule
import dk.latedeveloper.log.WakeRun
import dk.latedeveloper.log.WakeSource
import dk.latedeveloper.photos.DrawnPhotos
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
 * It reads and taps the screen the way a screen reader does, so the app runs as it does for anyone, on its own clock.
 *
 * Only runs when asked: am instrument -e screenshots 1
 */
@RunWith(AndroidJUnit4::class)
class StoreScreenshots {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val app = instrumentation.targetContext.applicationContext as LateDeveloperApp
    private val library = DrawnPhotos()
    private val permissions = PhoneLibrary.permissions + Manifest.permission.POST_NOTIFICATIONS

    @get:Rule val rules: RuleChain = RuleChain.outerRule(GrantPermissionRule.grant(*permissions.toTypedArray())).around(library)

    @Before fun onlyWhenAsked() = assumeTrue("Not asked for", InstrumentationRegistry.getArguments().getString("screenshots") == "1")

    @Test fun takeThem() {
        shell("mkdir -p $FOLDER")
        shoot("before", "2014:10:01 18:10:00", null)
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
            // At home they mostly photograph the inside of a pocket, which the app has no wish to show anyone.
            for (day in 10..21) library.shoot("home-$day", pocket, "2017:03:$day 12:00:00", 57.05 to 9.92)
            for ((i, name) in listOf("beacon", "beach", "truck", "steps", "boat").withIndex()) {
                shoot(name, "2017:04:14 1${i + 1}:30:00", 56.95 to 8.37)
            }
            findTheTrip()

            waitFor("Found that trip from April 2017.")
            take("03-trip")
            tap("Have a look")
            waitFor("After")
            tap("Keep it")
            waitFor("2 of 3")
            take("04-one-by-one")
        }
    }

    /** Works as on a charger, until the trip is in the buffer and nothing is before it. */
    private fun findTheTrip() = runBlocking {
        val run = WakeRun(app.log, WakeSource.CHARGING, 30 * 60_000L, state = app.phone::current)
        val work = CoroutineScope(Dispatchers.Default).launch { app.develop(run) }
        waitFor("Don’t open the door.")
        take("05-working", settle = 2_000)
        checkNotNull(find("Don’t open the door.")) { "The work was done before the picture was taken" }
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

    private val pocket: Bitmap = Bitmap.createBitmap(800, 600, Bitmap.Config.ARGB_8888).apply { eraseColor(Color.rgb(60, 40, 35)) }

    private fun shoot(name: String, taken: String, place: Pair<Double, Double>?) {
        val photo = instrumentation.context.assets.open("$name.jpg").use { it.readBytes() }
        library.shoot(name, photo, taken, place)
    }

    private fun waitFor(text: String): AccessibilityNodeInfo {
        val end = SystemClock.uptimeMillis() + 120_000
        while (true) {
            find(text)?.let { return it }
            check(SystemClock.uptimeMillis() < end) { "Never saw \"$text\"" }
            Thread.sleep(100)
        }
    }

    private fun find(text: String): AccessibilityNodeInfo? =
        instrumentation.uiAutomation.rootInActiveWindow?.let(::everything)?.find { it.text?.toString() == text }

    private fun everything(node: AccessibilityNodeInfo): Sequence<AccessibilityNodeInfo> = sequence {
        yield(node)
        for (i in 0 until node.childCount) node.getChild(i)?.let { yieldAll(everything(it)) }
    }

    private fun tap(text: String) {
        val button = generateSequence(waitFor(text)) { it.parent }.first { it.isClickable }
        check(button.performAction(AccessibilityNodeInfo.ACTION_CLICK)) { "Could not tap \"$text\"" }
    }

    /**
     * The whole screen with its status bar, which only the shell can take in full size.
     * An emulator without a graphics chip is seconds behind what the app says is on screen.
     */
    private fun take(name: String, settle: Long = 5_000) {
        Thread.sleep(settle)
        shell("screencap -p $FOLDER/$name.png")
    }

    private fun shell(command: String): String =
        ParcelFileDescriptor.AutoCloseInputStream(instrumentation.uiAutomation.executeShellCommand(command)).bufferedReader().use { it.readText() }

    private companion object {
        const val FOLDER = "/data/local/tmp/screenshots"
    }
}
