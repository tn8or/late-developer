package dk.latedeveloper.app

import android.Manifest
import android.app.LocaleManager
import android.app.NotificationManager
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import android.os.Build
import android.os.LocaleList
import android.os.SystemClock
import android.provider.MediaStore.Images.Media
import android.security.NetworkSecurityPolicy
import android.util.Log
import androidx.activity.compose.setContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.DeviceConfigurationOverride
import androidx.compose.ui.test.ComposeTimeoutException
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.FontScale
import androidx.compose.ui.test.ForcedSize
import androidx.compose.ui.test.Locales
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.UriHandler
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.isRoot
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.click
import androidx.compose.ui.test.doubleClick
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasScrollToIndexAction
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasScrollAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createEmptyComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.printToString
import androidx.compose.ui.test.then
import androidx.compose.ui.text.intl.LocaleList as ComposeLocales
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.rule.GrantPermissionRule
import androidx.test.runner.lifecycle.ActivityLifecycleMonitorRegistry
import androidx.test.runner.lifecycle.Stage
import dk.latedeveloper.darkroom.Copy
import dk.latedeveloper.darkroom.Figure
import dk.latedeveloper.darkroom.Problem
import dk.latedeveloper.darkroom.Review
import dk.latedeveloper.darkroom.Setting
import dk.latedeveloper.darkroom.Words
import dk.latedeveloper.photos.DrawnPhotos
import dk.latedeveloper.photos.DrawnPhotos.Companion.landscape
import dk.latedeveloper.photos.PhoneAlbum
import dk.latedeveloper.photos.PhoneLibrary
import dk.latedeveloper.photos.note
import dk.latedeveloper.rules.Box
import dk.latedeveloper.rules.DarkroomTime
import dk.latedeveloper.rules.ErrorReport
import dk.latedeveloper.rules.Freedom
import dk.latedeveloper.rules.Language
import dk.latedeveloper.rules.Sighting
import dk.latedeveloper.rules.State
import dk.latedeveloper.rules.Statistics
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.ExternalResource
import org.junit.rules.RuleChain
import org.junit.runner.RunWith
import java.io.File
import java.security.KeyStore
import javax.net.ssl.TrustManagerFactory
import javax.net.ssl.X509TrustManager

@OptIn(ExperimentalTestApi::class)
@RunWith(AndroidJUnit4::class)
class ScreensTest {
    private val drawn = DrawnPhotos()
    private val compose = createEmptyComposeRule()
    private val permissions = PhoneLibrary.permissions +
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) listOf(Manifest.permission.POST_NOTIFICATIONS) else emptyList()

    private val app = InstrumentationRegistry.getInstrumentation().targetContext.applicationContext as LateDeveloperApp

    /** The app lives on from test to test, and so does what it remembers. */
    private val emptyBuffer = object : ExternalResource() {
        override fun before() = empty()
        override fun after() = empty()
        private fun empty() = runBlocking {
            val photos = app.photos.await()
            photos.back()
            withTimeout(60_000) { photos.page.first { it != null && it !is Page.Look && it !is Page.Fetching && it !is Page.Developing } }
            for (item in app.darkroom.room.shelf.all.value) app.darkroom.room.shelf.remove(item.id)
            app.darkroom.choice.choose(Freedom.CLASSIC)
            app.darkroom.people.turnOff()
        }
    }

    @get:Rule val rules: RuleChain = RuleChain.outerRule(GrantPermissionRule.grant(*permissions.toTypedArray())).around(drawn).around(compose).around(emptyBuffer)

    private fun waitFor(text: String, millis: Long = 60_000) = try {
        compose.waitUntil("\"$text\"", millis) { shows(text) }
    } catch (e: ComposeTimeoutException) {
        throw AssertionError("${e.message}. On the screen: ${compose.onAllNodes(isRoot()).printToString()}", e)
    }
    private fun shows(text: String) = compose.onAllNodes(hasText(text)).fetchSemanticsNodes().isNotEmpty()
    private fun tap(text: String) = compose.onNodeWithText(text).performClick()
    /**
     * When the app opens, the page it had last is there for a moment before the current one. A tap in that moment is lost,
     * so this taps again. [inside] is only on the log's own page.
     */
    private fun openLog(inside: String = "Share log") {
        for (triesLeft in 5 downTo 0) {
            waitFor("Log")
            tap("Log")
            try {
                return waitFor(inside, 10_000)
            } catch (e: AssertionError) {
                if (triesLeft == 0) throw e
            }
        }
    }
    /** The words can be there before Android has drawn the window, and then there is nothing to take a picture of yet. */
    private fun picture(): Bitmap {
        val end = SystemClock.uptimeMillis() + 20_000
        while (true) {
            try {
                return compose.onRoot().captureToImage().asAndroidBitmap()
            } catch (e: Throwable) {
                if (SystemClock.uptimeMillis() > end) throw e
                Log.i("LateDeveloperTest", "No picture yet: $e")
                Thread.sleep(250)
            }
        }
    }
    private fun copies() = drawn.find("${Media.RELATIVE_PATH} = '${PhoneAlbum.FOLDER}'")

    private fun shoot(vararg numbers: Int) = runBlocking {
        for (i in numbers) drawn.shoot("late-developer-screen-$i", landscape(i), "2025:0$i:12 18:30:00", 55.0 + i to 9.0)
        app.darkroom.room.run()
    }

    /** As if what was shown today was shown the day before yesterday, so the next find doesn't have to wait. */
    private fun waitTwoDays() = app.darkroom.room.shelf.run {
        for (item in all.value) change(item.id) { old -> old.shownAt?.let { old.copy(shownAt = it - 2 * 86_400) } }
    }

    @Test fun fromHaveALookToSavedAndBackFromTheBin() {
        shoot(1, 4)
        ActivityScenario.launch(MainActivity::class.java).use {
            waitFor("Have a look")
            note("real-ready", picture())
            tap("Have a look")
            compose.waitUntil("both pictures", 60_000) { compose.onAllNodes(hasText("After")).fetchSemanticsNodes().isNotEmpty() }
            note("real-look", picture())
            // It opens on what was made of the photo, and a drag brings back how it was.
            compose.onNodeWithText("Before").assertDoesNotExist()
            compose.onNodeWithContentDescription("Compare before and after").performSemanticsAction(SemanticsActions.SetProgress) { it(1f) }
            compose.onNodeWithText("Before").assertIsDisplayed()
            compose.onNodeWithText("After").assertDoesNotExist()
            compose.onNodeWithContentDescription("Compare before and after").performTouchInput { click() }
            compose.onNodeWithContentDescription("After").assertIsDisplayed()
            val whole = picture()
            compose.onNodeWithContentDescription("After").performTouchInput { doubleClick() }
            compose.waitForIdle()
            assertFalse("a double tap zooms in", whole.sameAs(picture()))
            tap("Before")
            compose.onNodeWithContentDescription("Before").assertIsDisplayed()
            note("real-close-up", picture())
            compose.onNodeWithContentDescription("Back").performClick()
            tap("Keep it")
            waitFor("Saved.")
            assertEquals(1, copies().size)

            tap("Back to the darkroom")
            waitFor("The next one is hanging up to dry.")
            note("real-drying", picture())
            waitTwoDays()
            waitFor("Have a look")
            tap("Have a look")
            waitFor("Bin it")
            tap("Bin it")
            waitFor("Fair enough.")
            tap("Put it back")
            waitFor("Keep it")
            compose.onNodeWithContentDescription("Back").performClick()
            waitFor("Have a look")
            assertEquals("only what was kept is saved", 1, copies().size)
            assertEquals(1, app.darkroom.room.shelf.all.value.count { it.state == State.SHOWN })
        }
    }

    @Test fun theNotificationOpensThePhoto() {
        shoot(2)
        val words = app.darkroom.room.words(app.darkroom.room.next()!!, Language.ENGLISH)!!
        Telling.show(app, words)
        val manager = app.getSystemService(NotificationManager::class.java)
        compose.waitUntil("the notification", 10_000) { manager.activeNotifications.isNotEmpty() }
        val sent = manager.activeNotifications.single().notification
        assertEquals(words.title, sent.extras.getString("android.title"))
        assertEquals(listOf("Have a look", "Not now"), sent.actions.map { it.title.toString() })
        @Suppress("DEPRECATION") assertNotNull("the photo is in it", sent.extras.getParcelable<Bitmap>("android.picture"))

        ActivityScenario.launch<MainActivity>(Intent(app, MainActivity::class.java).putExtra(MainActivity.LOOK, true)).use {
            waitFor("Keep it")
            // Android takes it away a moment after it is told to.
            compose.waitUntil("it to go once the app is open", 10_000) { manager.activeNotifications.isEmpty() }
        }
    }

    private fun shared(uri: Uri) = Intent(Intent.ACTION_SEND).setType("image/jpeg").putExtra(Intent.EXTRA_STREAM, uri)
        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION).setClass(app, MainActivity::class.java)

    /** A file that isn't in the library, the way a chat app would share it. */
    private fun outside(name: String, write: (File) -> Unit): Uri {
        val file = File(app.cacheDir, "export/$name.jpg").apply { parentFile!!.mkdirs() }.also(write)
        return FileProvider.getUriForFile(app, "${app.packageName}.files", file)
    }

    private fun handed() = runBlocking { app.darkroom.library.handed() }

    @Test fun theAppIsInTheShareSheet() {
        val found = app.packageManager.queryIntentActivities(Intent(Intent.ACTION_SEND).setType("image/jpeg").setPackage(app.packageName), 0)
        assertEquals(listOf(MainActivity::class.java.name), found.map { it.activityInfo.name })
    }

    @Test fun aPhotoSharedFromTheLibraryIsDevelopedFromTheOriginal() {
        shoot(3)
        for (item in app.darkroom.room.shelf.all.value) app.darkroom.room.shelf.remove(item.id)
        val id = drawn.find("${Media.DISPLAY_NAME} = 'late-developer-screen-3.jpg'").single().id
        ActivityScenario.launch<MainActivity>(shared(PhoneLibrary.uri(id))).use {
            waitFor("After")
            note("shared-look", picture())
            val item = app.darkroom.room.shelf.all.value.single()
            // The app may have found it by itself in the meantime, because the emulator is charging. Then that suggestion opens.
            assertEquals(id, runBlocking { app.darkroom.room.original(item.photos.single().photo) }!!.mediaId)
            assertEquals("no copy is needed", 0, handed().size)
        }
    }

    @Test fun aPhotoSharedFromAnotherAppCanBeKept() {
        val uri = outside("late-developer-shared") { file -> file.outputStream().use { landscape(5).compress(Bitmap.CompressFormat.JPEG, 90, it) } }
        ActivityScenario.launch<MainActivity>(shared(uri)).use {
            waitFor("After")
            assertEquals(1, handed().size)
            compose.onNodeWithContentDescription("Back").performClick()
            waitFor("This one was your idea.")
            note("shared-ready", picture())
            tap("Have a look")
            waitFor("After")
            tap("Keep it")
            waitFor("Saved.")
            val minutes = (System.currentTimeMillis() - copies().single().taken) / 60_000
            assertTrue("it is dated when it was shared, $minutes minutes ago", minutes in 0..5)
        }
    }

    @Test fun somethingElseIsTurnedDown() {
        ActivityScenario.launch<MainActivity>(shared(outside("late-developer-not-a-photo") { it.writeText("not a photo") })).use {
            waitFor("He can’t make that out.")
            assertEquals(0, handed().size)
            assertEquals(0, app.darkroom.room.shelf.all.value.size)
            tap("Back to the darkroom")
        }
    }

    @Test fun oneMoreRoundFindsWhatIsLeftAndThenSaysSo() {
        shoot(1)
        drawn.shoot("late-developer-screen-4", landscape(4), "2025:04:12 18:30:00", 59.0 to 9.0)
        ActivityScenario.launch(MainActivity::class.java).use {
            waitFor("One more round")
            note("round", picture())
            tap("One more round")
            // The emulator is charging, so the app may have found both by itself already.
            compose.waitUntil("a photo, or nothing new", 60_000) { shows("Keep it") || shows("Found nothing new") }
            if (shows("Keep it")) {
                compose.onNodeWithContentDescription("Back").performClick()
                waitFor("One more round")
                tap("One more round")
                waitFor("Found nothing new")
            }
            note("round-nothing", picture())
            assertEquals(2, app.darkroom.room.shelf.all.value.size)
        }
    }

    @Test fun theLicencesAreInTheApp() {
        ActivityScenario.launch(MainActivity::class.java).use {
            openLog()
            waitFor("Licences")
            note("real-log", picture())
            tap("Licences")
            waitFor("Bagel Fat One")
            note("licences", picture())
            val list = compose.onNode(hasScrollAction())
            for ((name, words) in listOf("MIT and BSD 3-Clause" to "Copyright (c) 2020 Shiqi Yu", "Mozilla Public License 2.0" to "Source Code Form")) {
                list.performScrollToNode(hasText(name))
                tap(name)
                list.performScrollToNode(hasText(words, substring = true))
                note("licences-${words.takeLast(4).trim()}", picture())
            }
            compose.onNodeWithText("Back").performClick()
            waitFor("Share log")
            compose.onNodeWithText("Back").performClick()
            waitFor("Log")
        }
    }

    /** Android's own setting for the app's language, the way someone would change it. Null is the phone's own. */
    private fun speak(language: String?) {
        app.getSystemService(LocaleManager::class.java).applicationLocales = LocaleList.forLanguageTags(language.orEmpty())
        val expected = language ?: "en"
        // Android makes the screen anew for it. Looking for something on the old one as it goes away can make
        // Compose's test tools wait forever, so nothing is looked for until the new one is there.
        compose.waitUntil("the app to speak $expected", 20_000) {
            var onScreen = emptyList<String>()
            InstrumentationRegistry.getInstrumentation().runOnMainSync {
                onScreen = ActivityLifecycleMonitorRegistry.getInstance().getActivitiesInStage(Stage.RESUMED).map { it.getString(R.string.language) }
            }
            app.getString(R.string.language) == expected && onScreen.all { it == expected }
        }
    }

    @Test fun theWholeWayInDanish() {
        assumeTrue("Android can set one app's language", Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU)
        shoot(1)
        try {
            ActivityScenario.launch(MainActivity::class.java).use {
                waitFor("Have a look")
                // While the app is open, so what is already on screen has to change too.
                speak("da")
                waitFor("Tag et kig")
                waitFor("Fandt et billede fra januar 2025.")
                note("real-ready-da", picture())
                tap("Tag et kig")
                waitFor("Efter")
                note("real-look-da", picture())
                tap("Kassér det")
                waitFor("Fair nok.")
                tap("Tilbage til mørkekammeret")
                openLog(inside = "Del log")
                note("real-log-da", picture())
                tap("Statistik")
                waitFor("Send anonym statistik")
                note("statistics-da", picture())
                compose.onNodeWithText("Tilbage").performClick()
                waitFor("Del log")
                tap("Licenser")
                waitFor("De store overskrifter")
                compose.onNodeWithText("Tilbage").performClick()
                waitFor("Del log")
                compose.onNodeWithText("Tilbage").performClick()
                waitFor("Kasseret")
            }
            assertEquals("the log is in English on every phone", "charging", app.inEnglish().getString(R.string.waits_charging))
        } finally {
            speak(null)
        }
    }

    @Test fun everyFrameOnTheFilmHasRoomForItsWholePhoto() {
        assertEquals("two fit at full height", 100f, frameHeight(listOf(0.75f, 1.33f), 360.dp, 200.dp).value, 0.01f)
        assertEquals("never higher than there is room for", 60f, frameHeight(listOf(0.75f), 360.dp, 60.dp).value, 0.01f)
        val shapes = listOf(1.33f, 0.75f, 1.33f, 1.78f, 0.56f)
        val height = frameHeight(shapes, 304.dp, 100.dp)
        assertEquals("a long row fills the width", 304f, height.value * shapes.sum() + 4 * 7, 0.01f)
    }

    @Test fun aPhotoStaysOnTheScreenHoweverItIsZoomed() {
        val screen = Size(400f, 800f)
        val photo = Zoom.fitted(4f / 3, screen)
        assertEquals(Size(400f, 300f), photo)
        val middle = Offset(200f, 400f)
        fun Zoom.by(by: Float, around: Offset = middle, pan: Offset = Offset.Zero) = changed(by, around, pan, photo, screen)
        assertEquals("can't be moved when all of it is there", Zoom(), Zoom().by(1f, pan = Offset(50f, 50f)))
        assertEquals("never smaller", 1f, Zoom().by(0.5f).scale)
        assertEquals("never closer than this", Zoom.MOST, Zoom().by(20f).scale)
        assertEquals("what is under the finger stays there", Offset(200f, 0f), Zoom().by(3f, Offset(100f, 400f)).offset)
        assertEquals("not past the left edge", Offset(400f, 50f), Zoom().by(3f).by(1f, pan = Offset(900f, 900f)).offset)
        assertEquals("back in the middle when zoomed out", Zoom(), Zoom().by(3f, Offset.Zero).by(0.1f, Offset.Zero))
    }

    @Test fun aTapOnThePhotosOpensTheFind() {
        var looks = 0
        val actions = object : Actions { override fun look() { looks++ } }
        val photos = List(3) { landscape(it, 400, 300).asImageBitmap() }
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            fun show(pictures: Int) {
                scenario.onActivity { it.setContent { PhotoPage(Page.Ready(Words("Found one.", ""), photos.take(pictures)), actions) } }
                compose.waitForIdle()
            }
            show(3)
            compose.onNodeWithTag("film").performTouchInput { click() }
            compose.runOnIdle { assertEquals(1, looks) }
            show(1)
            compose.onNodeWithContentDescription(app.getString(R.string.developed_photo)).performTouchInput { click() }
            compose.runOnIdle { assertEquals(2, looks) }
        }
    }

    @Test fun everyPageFits() = everyPageFits("en", mapOf())

    @Test fun everyPageFitsInDanish() = everyPageFits("da", mapOf(
        "Found one from last July." to "Fandt et billede fra sidste juli.",
        "Found one from September 2024." to "Fandt et billede fra september 2024.",
        "Found that trip from last July." to "Fandt den der tur fra sidste juli.",
        "Found that trip with Ida, Karamel and Nougat from last September." to "Fandt den der tur med Ida, Karamel og Nougat fra sidste september.",
        "Five of them." to "Fem billeder.",
    ))

    @Test fun theStatisticsAreOffUntilTurnedOnAndShowWhatIsWaiting() {
        val tally = app.darkroom.room.tally
        tally.choose(false)
        shoot(6)
        ActivityScenario.launch(MainActivity::class.java).use {
            openLog()
            waitFor("Statistics")
            tap("Statistics")
            waitFor("Nothing is waiting to be sent.")
            compose.onNode(isToggleable()).assertIsOff().performClick()
            compose.waitUntil("a yes", 10_000) { tally.current.choice == true }
            compose.onNodeWithText("Back").performClick()
            waitFor("Share log")
            compose.onNodeWithText("Back").performClick()
            waitFor("Have a look")
            tap("Have a look")
            waitFor("After")
            tap("Keep it")
            waitFor("Saved.")
            tap("Back to the darkroom")
            openLog()
            waitFor("Statistics")
            tap("Statistics")
            waitFor("1 photo")
            note("statistics", picture())
            compose.onNode(isToggleable()).assertIsOn().performClick()
            waitFor("Nothing is waiting to be sent.")
            assertEquals(false, tally.current.choice)
        }
    }

    @Test fun howFarHeMayGoIsChosenUnderTheLogAndRemembered() {
        ActivityScenario.launch(MainActivity::class.java).use {
            openLog()
            tap("How far may he go?")
            waitFor("Hold the camera still")
            compose.onNodeWithText("Classic developing").assertIsSelected()
            compose.onNodeWithText("AI Balalaika").performScrollTo().assert(!hasClickAction())
            compose.onNodeWithText("Hold the camera still").performScrollTo().performClick()
            compose.waitUntil("the new choice", 10_000) { app.darkroom.choice.current == Freedom.STEADY }
            compose.waitForIdle()
            compose.onNodeWithText("Hold the camera still").assertIsSelected()
            compose.onNodeWithContentDescription("Back").performClick()
            waitFor("Share log")
        }
    }

    /** Has him see the same animal and the same person in all the photos, because nobody is in the drawn ones. */
    private fun meetEveryone(numbers: IntRange) = runBlocking {
        val room = app.darkroom.room
        // With everything looked at, no other run comes and looks again.
        room.run()
        for (i in numbers) {
            val id = drawn.find("${Media.DISPLAY_NAME} = 'late-developer-screen-$i.jpg'").single().id
            val photo = app.darkroom.library.photo(id)!!
            val key = room.ask(photo)!!.photo
            val both = listOf(Sighting.Kind.ANIMAL, Sighting.Kind.PERSON).mapIndexed { n, kind ->
                Figure(kind, Box(0.1 + n * 0.5, 0.2, 0.3, 0.4), FloatArray(8) { if (it == n) 1f else 0f })
            }
            assertTrue(app.darkroom.people.look(key, photo.modified, { both }) { app.darkroom.library.picture(photo, 200) })
        }
        app.darkroom.people.save()
    }

    @Test fun heOnlyLearnsWhoIsWhoAfterAYesAndForgetsThemAgain() {
        shoot(1, 2, 3, 4, 5)
        val people = app.darkroom.people
        val folder = File(app.noBackupFilesDir, "people")
        assertFalse(folder.exists())
        fun name(name: String) {
            waitFor("Remember the name")
            compose.onNode(hasSetTextAction()).performTextInput(name)
            tap("Remember the name")
            waitFor("Right. $name.")
        }
        ActivityScenario.launch(MainActivity::class.java).use {
            openLog()
            tap("People and animals")
            waitFor("May he learn who’s who?")
            tap("No thanks")
            waitFor("Share log")
            assertFalse(people.isOn)
            tap("People and animals")
            waitFor("Yes, let him learn")
            tap("Yes, let him learn")
            waitFor("He knows nobody yet.")
            meetEveryone(1..5)
            waitFor("Who is this?")
            tap("Who is this?")
            waitFor("1 of 2")
            name("Ida")
            tap("Next")
            waitFor("2 of 2")
            note("people-who", picture())
            name("Kiks")
            tap("Done")
            waitFor("The ones he knows.")
            compose.waitUntil("the pictures", 60_000) { shows("Kiks") && shows("Ida") }
            note("people-list", picture())
            tap("Kiks")
            waitFor("Forget Kiks")
            note("people-someone", picture())
            tap("Don’t show photos with Kiks")
            waitFor("Show photos with Kiks again")
            tap("Forget Kiks")
            waitFor("Forget Kiks?")
            tap("Forget")
            waitFor("The ones he knows.")
            assertEquals(listOf("Ida"), people.all.value.known.map { it.name })
            tap("Forget everyone")
            waitFor("Forget everyone?")
            tap("Forget")
            waitFor("May he learn who’s who?")
            assertFalse(people.isOn)
            assertFalse(folder.exists())
        }
    }

    @Test fun theNewestErrorIsShownFromTheLogAndATestCantSendIt() {
        app.darkroom.room.problems.note("copies not saved: a test")
        ActivityScenario.launch(MainActivity::class.java).use {
            openLog()
            waitFor("Send the newest error to the developer")
            tap("Send the newest error to the developer")
            waitFor("copies not saved: a test")
            compose.onNodeWithText("${Build.MANUFACTURER} ${Build.MODEL}", substring = true).assertIsDisplayed()
            waitFor("This version of the app can’t send it.")
            tap("Back")
            waitFor("Share log")
        }
    }

    @Test fun anErrorIsOnlySentByThePress() {
        val report = ErrorReport.of("copies not saved: IOException at PhoneAlbum.kt:198", "samsung SM-S942B", "17", "0.1", "12")
        val sent = mutableListOf<ErrorReport>()
        val actions = object : Actions { override fun sendProblem(report: ErrorReport) { sent += report } }
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            fun show(language: String, sending: Problem.Sending) {
                scenario.onActivity { it.setContent { DeviceConfigurationOverride(DeviceConfigurationOverride.Locales(ComposeLocales(language))) { ProblemScreen(Page.Problem(Problem(report, sending), canSend = true), actions) } } }
                compose.waitForIdle()
            }
            show("da", Problem.Sending.NO)
            note("error-da", picture())
            assertTrue(sent.isEmpty())
            tap("Send til udvikleren")
            compose.waitForIdle()
            assertEquals(listOf(report), sent)
            show("en", Problem.Sending.FAILED)
            waitFor("It didn’t get through. Try again later.")
            note("error-en", picture())
            show("en", Problem.Sending.SENT)
            waitFor("Sent. Thanks for the help.")
            compose.onNodeWithText("Send to the developer").assertDoesNotExist()
        }
    }

    @Test fun thePolicyOpensFromTheQuestionAndFromTheStatistics() {
        val opened = mutableListOf<String>()
        val browser = object : UriHandler { override fun openUri(uri: String) { opened += uri } }
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            val screens = listOf<@Composable () -> Unit>({ PhotoPage(Page.Question(Setting.STATISTICS), Actions) }, { StatisticsScreen(Statistics(), Actions) })
            for (screen in screens) {
                scenario.onActivity { it.setContent { CompositionLocalProvider(LocalUriHandler provides browser) { screen() } } }
                compose.waitForIdle()
                compose.onNodeWithText("Privacy policy").performClick()
                compose.waitForIdle()
            }
        }
        assertEquals(List(2) { "https://latedeveloper.dk/privacy/" }, opened)
    }

    @Test fun nothingIsSentFromATestAndNoOtherServerIsTrusted() {
        assertEquals("", BuildConfig.STATISTICS_ADDRESS)
        assertEquals("", BuildConfig.ERRORS_ADDRESS)
        assertFalse(NetworkSecurityPolicy.getInstance().isCleartextTrafficPermitted)
        // Who vouches for a server that isn't named in res/xml/network.xml: nobody.
        val trust = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm()).apply { init(null as KeyStore?) }
        assertEquals(0, trust.trustManagers.filterIsInstance<X509TrustManager>().single().acceptedIssuers.size)
    }

    /** Every page on an ordinary phone, and on a small one with large text. All the buttons have to be there. */
    private fun everyPageFits(language: String, translated: Map<String, String>) {
        fun say(english: String) = if (language == "en") english else translated.getValue(english)
        val photos = (1..5).map { landscape(it, 800, if (it == 2) 1000 else 600).asImageBitmap() }
        val five = Review(listOf("a", "b", "c", "d", "e"))
        val strip = five.photos.zip(photos).toMap()
        val some = five.keep().bin()
        val many = (1..24).map { "$it" }
        val far = many.take(15).fold(Review(many)) { review, _ -> review.keep() }
        val known = listOf("Kiks", "Pelle", "Nougat", "Ida").mapIndexed { i, name -> Known("$i", name, 1 + i * 11, photos[i], isHidden = i == 1) }
        val pages = mapOf(
            "access" to Page.Access(false), "working" to Page.Working(2), "nothing" to Page.Nothing(2), "drying" to Page.Drying(2, listOf(0.85, 0.5, 0.17).mapIndexed { i, clarity -> Page.Drying.Hanging(photos[i], clarity) }),
            "drying-one" to Page.Drying(line = listOf(Page.Drying.Hanging(photos[1], 0.7))), "drying-lazy" to Page.Drying(line = listOf(Page.Drying.Hanging(photos[1], 0.7)), mood = DarkroomTime.Mood.LAZY), "not-started" to Page.Nothing(hasStarted = false),
            "ready" to Page.Ready(Words(say("Found one from last July."), ""), photos.take(1), 1),
            "ready-tall" to Page.Ready(Words(say("Found one from September 2024."), ""), photos.slice(1..1)),
            "ready-series" to Page.Ready(Words(say("Found that trip from last July."), say("Five of them.")), photos),
            "ready-names" to Page.Ready(Words(say("Found that trip with Ida, Karamel and Nougat from last September."), say("Five of them.")), photos),
            "look" to Page.Look(Review(listOf("a")), false, photos[0], photos[2]),
            "look-tall" to Page.Look(Review(listOf("a")), false, photos[1], photos[1]),
            "look-series" to Page.Look(some, true, photos[2], photos[3], strip = strip, copies = mapOf("a" to Copy.SAVED)),
            "look-series-not-saved" to Page.Look(some.keep().keep(), true, photos[2], photos[3], strip = strip, copies = mapOf("a" to Copy.SAVED, "c" to Copy.FAILED)),
            "look-long-series" to Page.Look(far, true, photos[2], photos[3], strip = many.associateWith { photos[it.toInt() % 5] }, copies = far.kept.associateWith { Copy.SAVED }),
            "look-names" to Page.Look(Review(listOf("a")), false, photos[0], photos[2], named = listOf(Page.Look.Named("f", "3", "Ida", photos[3]))),
            "look-strangers" to Page.Look(Review(listOf("a")), false, photos[0], photos[2], strangers = listOf(Page.Look.Stranger("f", "Nougat", photos[3]), Page.Look.Stranger("g", null, photos[1]))),
            "look-series-names" to Page.Look(some, true, photos[2], photos[3], strip = strip, named = known.mapIndexed { i, who -> Page.Look.Named("$i", who.id, who.name, photos[i], isCorrected = i == 0) }),
            "done" to Page.Done("x", some.keepRest()), "done-all" to Page.Done("x", five.keepRest()),
            "saving" to Page.Saving(), "not-saved" to Page.Saving(true), "not-saved-why" to Page.Saving(true, hasProblem = true), "kept" to Page.Kept, "binned" to Page.Binned("x"), "fetching" to Page.Fetching,
            "developing" to Page.Developing, "unreadable" to Page.Unreadable, "question" to Page.Question(Setting.STATISTICS),
            "question-people" to Page.Question(Setting.PEOPLE, 1, 3), "question-moment" to Page.Question(Setting.MOMENT, 2, 3),
            "bin" to Page.Bin(photos.mapIndexed { i, it -> Page.Bin.Item("$i", say("Found one from September 2024."), it) }),
            "how-far" to Page.HowFar(Freedom.STEADY),
            "may-he-know" to Page.MayHeKnow, "people-none" to Page.People(emptyList(), canAsk = false), "people" to Page.People(known, canAsk = true),
            "who-person" to Page.Who("g", photos[0], 12, hasOthers = true, number = 1, count = 5),
            "who-animals" to Page.Who("g", photos[0], 5, hasOthers = false, Page.Who.Animals(strip, setOf("b"), emptyList())),
            "who-likely" to Page.Who("g", photos[0], 5, hasOthers = true, Page.Who.Animals(strip, setOf("b"), known.take(3).map { Page.Who.Named(it.id, it.name) })),
            "which-one" to Page.WhichOne(photos[1], known), "met" to Page.Met("Nougat", false, photos.take(2)), "met-new" to Page.Met("Nougat", true, photos.take(1), hasMore = true),
            "someone" to Page.Someone(known[0], strip), "forget" to Page.Forget("Nougat"), "forget-all" to Page.Forget(null),
        )
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            for ((name, page) in pages) for (small in listOf(false, true)) {
                scenario.onActivity { activity ->
                    activity.setContent {
                        val speaking = DeviceConfigurationOverride.Locales(ComposeLocales(language))
                        DeviceConfigurationOverride(
                            if (!small) speaking
                            else speaking then DeviceConfigurationOverride.ForcedSize(DpSize(320.dp, 600.dp)) then DeviceConfigurationOverride.FontScale(1.3f),
                        ) { PhotoPage(page, Actions) }
                    }
                }
                compose.waitForIdle()
                note(listOfNotNull(name, "small".takeIf { small }, language.takeIf { it != "en" }).joinToString("-"), picture())
                if (page == Page.Kept) compose.onNodeWithText(if (language == "da") "Gemt." else "Saved.").assertIsDisplayed()
                if (page !is Page.Bin && page !is Page.HowFar) {
                    // Animals that look alike can be scrolled to. A long strip runs off the edge, but the photo being looked at has to be in view.
                    val buttons = compose.onAllNodes(hasClickAction() and isToggleable().not() and hasAnyAncestor(hasScrollToIndexAction()).not())
                    if (page is Page.Look && page.review.photos.size > 7) {
                        val at = page.review.photos.indexOf(page.review.current) + 1
                        compose.onNodeWithContentDescription("${if (language == "da") "Billede" else "Photo"} $at").assertIsDisplayed()
                    }
                    for (i in buttons.fetchSemanticsNodes().indices) buttons[i].assertIsDisplayed()
                }
            }
        }
    }
}
