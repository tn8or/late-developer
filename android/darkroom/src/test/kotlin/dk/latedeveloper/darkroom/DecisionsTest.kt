package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.DAY
import dk.latedeveloper.rules.Freedom
import dk.latedeveloper.rules.Moment
import dk.latedeveloper.rules.Proposals
import kotlinx.coroutines.runBlocking
import java.io.File
import kotlin.io.path.createTempDirectory
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** He asks about each setting that the user hasn't decided on, once. */
class DecisionsTest {
    private val folder = createTempDirectory().toFile()
    private val library = FakeLibrary()
    private var now = NOW
    private fun room() = Darkroom(library, FakeEyes(), FakeAlbum(), FakePreviews(), folder, clock = { Moment(now, 0) }, seed = { 7uL })
    private val choice = Choice(File(folder, "freedom"))
    private val room = room()
    private val visit = Visit(room, choice)
    @AfterTest fun clean() { folder.deleteRecursively() }

    private val place get() = visit.place.value

    private fun decide(times: Int = 1) = runBlocking {
        repeat(times) {
            now += 2 * DAY   // he may skip one
            visit.look()
            visit.bin()
            visit.moveOn()
        }
    }

    private fun fill() = runBlocking {
        for (i in 1L..14) library.add(i, NOW - (400 + i * 9) * DAY)
        room.run()
    }

    @Test fun `he goes through them one by one, and nothing is on without a yes`() {
        fill()
        decide(Proposals.STATISTICS_ASK_AFTER - 1)
        assertEquals(Place.Front, place)
        decide()
        assertEquals(Place.Question(Setting.PEOPLE, listOf(Setting.MOMENT, Setting.STATISTICS)), place)
        visit.answer(Setting.PEOPLE, false)
        val second = place as Place.Question
        assertEquals(listOf(Setting.MOMENT, 2, 3), listOf(second.setting, second.number, second.count))
        visit.answer(Setting.PEOPLE, true)
        assertEquals(second, place, "a second tap on the one before doesn't count")
        assertFalse(room.people.isOn)
        visit.answer(Setting.MOMENT, true)
        assertEquals(Freedom.STEADY, choice.current)
        assertNull(room.tally.current.choice)
        visit.answer(Setting.STATISTICS, false)
        assertEquals(Place.Front, place)

        decide()
        assertEquals(Place.Front, place)
        assertTrue(room().decisions.isSettled(Setting.PEOPLE), "also after a restart")
    }

    @Test fun `what was chosen on the pages isn't asked about`() = runBlocking {
        fill()
        visit.openHowFar()
        visit.choose(Freedom.CLASSIC)
        visit.openPeople()
        visit.declinePeople()
        assertEquals(Place.Log, place)
        visit.back()
        decide(10)
        assertEquals(Place.Question(Setting.STATISTICS), place)
    }

    @Test fun `someone who forgot everyone isn't asked to begin again`() = runBlocking {
        fill()
        visit.meetPeople()
        visit.openForget(null)
        visit.forget()
        visit.back()
        visit.back()
        decide(10)
        assertEquals(Setting.MOMENT, (place as Place.Question).setting)
    }

    @Test fun `those without an answer wait for another day`() = runBlocking {
        fill()
        decide(10)
        val again = Visit(room(), choice)   // the app was closed in the middle of it
        again.look()
        again.bin()
        again.moveOn()
        assertEquals(Place.Front, again.place.value)
        now += 2 * DAY   // he may skip one
        again.look()
        again.bin()
        again.moveOn()
        assertEquals(Setting.PEOPLE, (again.place.value as Place.Question).setting)
    }
}
