package dk.latedeveloper.darkroom

import com.sun.net.httpserver.HttpExchange
import com.sun.net.httpserver.HttpServer
import dk.latedeveloper.rules.Box
import dk.latedeveloper.rules.DAY
import dk.latedeveloper.rules.Edit
import dk.latedeveloper.rules.Kind
import dk.latedeveloper.rules.Moment
import dk.latedeveloper.rules.Report
import kotlinx.coroutines.runBlocking
import java.io.File
import java.net.InetSocketAddress
import kotlin.io.path.createTempDirectory
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** The anonymous statistics: counted at each decision, and sent once a week if the user said yes. */
class TallyTest {
    private val folder = createTempDirectory().toFile()
    private val library = FakeLibrary()
    private var now = NOW
    private val eyes = FakeEyes()
    private fun room() = Darkroom(library, eyes, FakeAlbum(), FakePreviews(), folder, clock = { Moment(now, 0) }, seed = { 7uL })
    private val room = room()
    private val visit = Visit(room)
    @AfterTest fun clean() { folder.deleteRecursively() }

    private val waiting get() = room.tally.current.edits

    private fun fill(count: Int) = runBlocking {
        for (i in 1L..count) library.add(i, NOW - (400 + i * 9) * DAY)
        room.run()
    }

    /** One a day. */
    private fun decide(keep: Boolean) = runBlocking {
        now += DAY
        visit.look()
        if (keep) visit.keep() else visit.bin()
    }

    // Counting

    @Test fun `nothing is counted until the user says yes`() {
        fill(3)
        decide(true)
        assertTrue(waiting.isEmpty())
        room.tally.choose(true)
        decide(true)
        decide(false)
        assertEquals(2, waiting.sumOf { it.count })
        assertEquals(1, waiting.filter { it.kept }.sumOf { it.count })
    }

    @Test fun `it is remembered, and off deletes what was waiting`() {
        fill(1)
        room.tally.choose(true)
        decide(true)
        assertEquals(waiting, room().tally.current.edits)
        assertEquals(1, waiting.size)
        room.tally.choose(false)
        assertTrue(waiting.isEmpty())
        val stored = File(folder, "statistics.json").readText()
        assertFalse("style" in stored, stored)
    }

    @Test fun `an undone crop counts as undone, also after a restart`() = runBlocking {
        // A small subject off to the side is worth a crop.
        eyes.faces = listOf(Box(0.76, 0.72, 0.2, 0.25))
        fill(1)
        room.tally.choose(true)
        visit.look()
        val key = assertIs<Place.Look>(visit.place.value).review.current
        val id = room.shelf.all.value.single().id
        val recipe = room.shelf[id]!!.photos.single().recipe!!
        assertTrue(recipe.crop != null, "the drawn photo is cropped")
        visit.toggleCrop()
        val again = Visit(room())
        again.look()
        assertEquals(setOf(key), assertIs<Place.Look>(again.place.value).uncropped)
        again.toggleCrop()
        assertEquals(emptySet(), assertIs<Place.Look>(again.place.value).uncropped)
        again.toggleCrop()
        val last = room()
        last.decide(id, setOf(key))
        assertEquals(Edit.Crop.UNDONE, last.tally.current.edits.single().crop)
        assertTrue(last.notes.current.uncropped.isEmpty(), "and it is forgotten again")
    }

    @Test fun `a photo that the user shared to the app doesn't count`() = runBlocking {
        room.tally.choose(true)
        val item = room.ask(library.hand(1, now))!!.item
        room.decide(item.id, emptySet())
        assertTrue(waiting.isEmpty())
    }

    // Asking

    @Test fun `it asks once, after ten decisions, on the way back to the front`() = runBlocking {
        fill(13)
        repeat(9) { decide(it % 2 == 0); visit.moveOn(); assertEquals(Place.Front, visit.place.value) }
        decide(true)
        assertEquals(Place.Kept, visit.place.value, "never instead of the answer")
        visit.moveOn()
        assertEquals(Place.Question, visit.place.value)
        visit.allowStatistics(true)
        assertEquals(Place.Front, visit.place.value)
        assertEquals(true, room.tally.current.choice)
        decide(true)
        visit.moveOn()
        assertEquals(Place.Front, visit.place.value)
    }

    @Test fun `closing the question is a no`() = runBlocking {
        fill(12)
        repeat(10) { decide(true); visit.moveOn() }
        assertEquals(Place.Question, visit.place.value)
        assertTrue(visit.back())
        assertEquals(Place.Front, visit.place.value)
        assertEquals(false, room.tally.current.choice)
        decide(true)
        visit.moveOn()
        assertEquals(Place.Front, visit.place.value)
    }

    @Test fun `a photo that is shared goes before the question`() = runBlocking {
        fill(12)
        repeat(9) { decide(true); visit.moveOn() }
        decide(true)
        visit.ask { library.hand(50, now) }
        assertIs<Place.Look>(visit.place.value)
        assertNull(room.tally.current.choice)
    }

    @Test fun `the page is reached from the log`() = runBlocking {
        visit.openLog()
        visit.openStatistics()
        assertEquals(Place.Statistics, visit.place.value)
        visit.back()
        assertEquals(Place.Log, visit.place.value)
    }

    // Sending

    private val sent = mutableListOf<Report>()
    private var works = true
    private suspend fun send() = room.sendStatistics("1.2") { sent += it; works }

    private fun count() { fill(2); room.tally.choose(true); decide(true) }

    @Test fun `sent once a week, and then taken out of the count`() = runBlocking {
        count()
        send()
        now += 6 * DAY
        send()
        assertTrue(sent.isEmpty())
        now += DAY
        val before = waiting
        send()
        assertEquals(listOf(Report(app = "1.2", edits = before)), sent)
        assertTrue(waiting.isEmpty())
        now += 30 * DAY
        send()
        assertEquals(1, sent.size, "nothing to send")
    }

    @Test fun `if it fails, everything stays and it waits a day`() = runBlocking {
        count()
        val before = waiting
        works = false
        now += 7 * DAY
        send()
        send()
        assertEquals(1, sent.size)
        assertEquals(before, waiting)
        now += DAY - 1
        room().sendStatistics("1.2") { sent += it; true }
        assertEquals(1, sent.size, "also after a restart")
        works = true
        now += 1
        send()
        assertEquals(2, sent.size)
        assertTrue(waiting.isEmpty())
    }

    @Test fun `a clock that was set back doesn't stop it for good`() = runBlocking {
        count()
        works = false
        now += 400 * DAY
        send()
        now -= 390 * DAY
        works = true
        send()
        assertEquals(2, sent.size)
    }

    @Test fun `turned off while it is being sent, it stays off`() = runBlocking {
        count()
        now += 7 * DAY
        room.sendStatistics("1.2") { room.tally.choose(false); true }
        assertEquals(false, room.tally.current.choice)
        assertTrue(waiting.isEmpty())
    }

    @Test fun `only the numbers of the app's version`() {
        assertEquals("0.1", Mail.version("0.1"))
        assertEquals("1.2.3", Mail.version("1.2.3-beta4"))
        assertEquals("1.2.3", Mail.version("1.2.3.4"))
        assertNull(Mail.version("beta"))
    }

    // Over the wire

    private class Letter(val method: String, val headers: Map<String, List<String>>, val body: String)

    private fun <T> server(status: Int, headers: Map<String, String> = emptyMap(), step: (String, List<Letter>) -> T): T {
        val letters = mutableListOf<Letter>()
        val server = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0)
        server.createContext("/") { call: HttpExchange ->
            letters += Letter(call.requestMethod, call.requestHeaders.toMap(), call.requestBody.bufferedReader().readText())
            headers.forEach { (name, value) -> call.responseHeaders.add(name, value) }
            call.sendResponseHeaders(status, -1)
            call.close()
        }
        server.start()
        try { return step("http://127.0.0.1:${server.address.port}/statistics", letters) } finally { server.stop(0) }
    }

    private val report = Report(app = "1.2", edits = listOf(Edit("warm", Edit.Light.SOME, Edit.Colour.LITTLE, Edit.Crop.NONE, series = false, kept = true, count = 3)))

    @Test fun `it sends the report and nothing about the phone`() = server(204) { address, letters ->
        assertTrue(runBlocking { Mail(address).send(report) })
        val letter = letters.single()
        assertEquals("POST", letter.method)
        assertEquals(
            """{"version":1,"platform":"android","app":"1.2","edits":[{"style":"warm","light":"some","colour":"little","crop":"none","series":false,"kept":true,"count":3}]}""",
            letter.body,
        )
        val headers = letter.headers.mapKeys { it.key.lowercase() }
        assertEquals(listOf("LateDeveloper"), headers["user-agent"])
        assertEquals(listOf("application/json"), headers["content-type"])
        assertFalse("cookie" in headers)
        assertFalse("accept-language" in headers)
    }

    @Test fun `only 204 is received`() {
        for (status in listOf(200, 400, 429, 500)) server(status) { address, _ -> assertFalse(runBlocking { Mail(address).send(report) }, "$status") }
    }

    @Test fun `a redirect isn't followed`() = server(204) { elsewhere, letters ->
        server(307, mapOf("Location" to elsewhere)) { address, _ -> assertFalse(runBlocking { Mail(address).send(report) }) }
        assertTrue(letters.isEmpty())
    }

    @Test fun `no network is no crash`() {
        assertFalse(runBlocking { Mail("http://127.0.0.1:1/statistics").send(report) })
    }

    @Test fun `the statistics are kept apart from everything else`() {
        fill(1)
        assertEquals(Kind.SINGLE, room.shelf.all.value.single().kind)
        assertFalse(File(folder, "statistics.json").exists(), "nothing is stored before there is an answer")
    }
}
