package dk.latedeveloper.app

import android.Manifest
import android.app.LocaleManager
import android.graphics.Bitmap
import android.graphics.Color
import android.os.Bundle
import android.os.LocaleList
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.view.accessibility.AccessibilityNodeInfo
import androidx.annotation.StringRes
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.rule.GrantPermissionRule
import dk.latedeveloper.log.WakeRun
import dk.latedeveloper.log.WakeSource
import dk.latedeveloper.photos.DrawnPhotos
import dk.latedeveloper.photos.PhoneLibrary
import dk.latedeveloper.rules.Kind
import dk.latedeveloper.rules.Suggestion
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import org.junit.After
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
 * Only runs when asked, for one language: am instrument -e screenshots da
 */
@RunWith(AndroidJUnit4::class)
class StoreScreenshots {
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val app = instrumentation.targetContext.applicationContext as LateDeveloperApp
    private val library = DrawnPhotos()
    private val permissions = PhoneLibrary.permissions + Manifest.permission.POST_NOTIFICATIONS

    @get:Rule val rules: RuleChain = RuleChain.outerRule(GrantPermissionRule.grant(*permissions.toTypedArray())).around(library)

    private val language: String? = InstrumentationRegistry.getArguments().getString("screenshots")
    private val folder = "$FOLDER/$language"

    @Before fun onlyWhenAsked() {
        assumeTrue("Not asked for", language != null)
        speak(language)
    }

    @After fun resetLanguage() { if (language != null) speak(null) }

    /** Android's own setting for the app's language. Null is the phone's own, which is English here. */
    private fun speak(language: String?) {
        app.getSystemService(LocaleManager::class.java).applicationLocales = LocaleList.forLanguageTags(language.orEmpty())
        val expected = language ?: "en"
        until("the app to speak $expected") { (app.getString(R.string.language) == expected).takeIf { it } }
    }

    @Test fun takeThem() {
        shell("mkdir -p $folder")
        shoot("rabbit", "2026:07:12 14:10:00", null)
        runBlocking { app.darkroom.room.run() }

        ActivityScenario.launch(MainActivity::class.java).use {
            waitFor(R.string.look)
            take("01-found")
            tap(R.string.look)
            waitFor(R.string.after)
            showBoth()
            take("02-before-and-after")
            tap(R.string.keep_it)
            waitFor(R.string.saved_title)
            take("06-saved")
            tap(R.string.back_to_darkroom)
            waitFor(R.string.nothing_title)
            // The next find would otherwise wait until tomorrow.
            app.darkroom.room.shelf.run { for (item in all.value) change(item.id) { old -> old.shownAt?.let { old.copy(shownAt = it - 2 * 86_400) } } }

            // A day at the beach is a trip only for someone who lives somewhere else.
            // At home they mostly photograph the inside of a pocket, which the app has no wish to show anyone.
            for (day in 10..21) library.shoot("home-$day", pocket, "2017:03:$day 12:00:00", 57.05 to 9.92)
            for ((i, name) in listOf("beacon", "beach", "truck", "steps", "boat").withIndex()) {
                shoot(name, "2017:04:14 1${i + 1}:30:00", 56.95 to 8.37)
            }
            val trip = findTheTrip()

            waitFor(app.darkroom.room.words(trip, app.language())!!.title)
            take("03-trip")
            tap(R.string.look)
            waitFor(R.string.after)
            tap(R.string.keep_it)
            waitFor(app.getString(R.string.one_of, 2, trip.photos.size))
            showBoth()
            take("04-one-by-one")
        }
    }

    /** Works as on a charger, until the trip is in the buffer and nothing is before it. */
    private fun findTheTrip(): Suggestion = runBlocking {
        val run = WakeRun(app.log, WakeSource.CHARGING, 30 * 60_000L, state = app.phone::current)
        val work = CoroutineScope(Dispatchers.Default).launch { app.develop(run) }
        waitFor(R.string.working_title)
        take("05-working", settle = 2_000)
        checkNotNull(find(app.getString(R.string.working_title))) { "The work was done before the picture was taken" }
        work.cancelAndJoin()

        val shelf = app.darkroom.room.shelf
        // Chance decides whether a single photo or a series is picked next.
        repeat(10) {
            app.darkroom.room.run()
            val trip = shelf.all.value.find { it.kind == Kind.TRIP }
            for (other in shelf.all.value) if (other.id != trip?.id) shelf.remove(other.id)
            if (trip != null) return@runBlocking trip
        }
        error("No trip was found")
    }

    private val pocket: Bitmap = Bitmap.createBitmap(800, 600, Bitmap.Config.ARGB_8888).apply { eraseColor(Color.rgb(60, 40, 35)) }

    private fun shoot(name: String, taken: String, place: Pair<Double, Double>?) {
        val photo = instrumentation.context.assets.open("$name.jpg").use { it.readBytes() }
        library.shoot(name, photo, taken, place)
    }

    private fun waitFor(@StringRes text: Int) = waitFor(app.getString(text))
    private fun waitFor(text: String): AccessibilityNodeInfo = until("\"$text\"") { find(text) }

    private fun <T : Any> until(what: String, look: () -> T?): T {
        val end = SystemClock.uptimeMillis() + 120_000
        while (true) {
            look()?.let { return it }
            check(SystemClock.uptimeMillis() < end) { "Waited in vain for $what. On screen: ${onScreen()}" }
            Thread.sleep(100)
        }
    }

    /** Which app is in front, what it says, and a picture of it that take.sh brings home with the others. */
    private fun onScreen(): String {
        shell("screencap -p $folder/stuck.png")
        val window = instrumentation.uiAutomation.rootInActiveWindow ?: return "no window that can be read"
        val words = everything(window).mapNotNull { it.text ?: it.contentDescription }.joinToString(" | ")
        return "${window.packageName}: $words"
    }

    private fun find(text: String): AccessibilityNodeInfo? =
        instrumentation.uiAutomation.rootInActiveWindow?.let(::everything)?.find { it.text?.toString() == text }

    private fun everything(node: AccessibilityNodeInfo): Sequence<AccessibilityNodeInfo> = sequence {
        yield(node)
        for (i in 0 until node.childCount) node.getChild(i)?.let { yieldAll(everything(it)) }
    }

    private fun tap(@StringRes text: Int) {
        val button = generateSequence(waitFor(text)) { it.parent }.first { it.isClickable }
        check(button.performAction(AccessibilityNodeInfo.ACTION_CLICK)) { "Could not tap \"${app.getString(text)}\"" }
    }

    /** Half before and half after. A photo opens on after. */
    private fun showBoth() {
        val name = app.getString(R.string.compare)
        val slider = until("\"$name\"") {
            instrumentation.uiAutomation.rootInActiveWindow?.let(::everything)?.find { it.contentDescription?.toString() == name }
        }
        val half = Bundle().apply { putFloat(AccessibilityNodeInfo.ACTION_ARGUMENT_PROGRESS_VALUE, 0.5f) }
        check(slider.performAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_SET_PROGRESS.id, half)) { "Could not move \"$name\"" }
    }

    /**
     * The whole screen with its status bar, which only the shell can take in full size.
     * An emulator without a graphics chip is seconds behind what the app says is on screen.
     */
    private fun take(name: String, settle: Long = 5_000) {
        Thread.sleep(settle)
        shell("screencap -p $folder/$name.png")
    }

    private fun shell(command: String): String =
        ParcelFileDescriptor.AutoCloseInputStream(instrumentation.uiAutomation.executeShellCommand(command)).bufferedReader().use { it.readText() }

    private companion object {
        const val FOLDER = "/data/local/tmp/screenshots"
    }
}
