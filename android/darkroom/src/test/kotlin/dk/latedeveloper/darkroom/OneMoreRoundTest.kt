package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.DAY
import dk.latedeveloper.rules.Moment
import dk.latedeveloper.rules.State
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import java.io.File
import kotlin.io.path.createTempDirectory
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertIs
import kotlin.test.assertTrue

/** The round that a tester asks for. */
class OneMoreRoundTest {
    private val folder = createTempDirectory().toFile()
    private val library = FakeLibrary()
    private val previews = FakePreviews()
    @AfterTest fun clean() { folder.deleteRecursively() }

    private fun darkroom() = Darkroom(library, FakeEyes(), FakeAlbum(), previews, folder, clock = { Moment(NOW, 0) }, seed = { 7uL })
    private fun buffer() = Shelf(File(folder, "buffer")).all.value
    private fun scattered(count: Int) { for (i in 1L..count) library.add(i, NOW - (400 + i * 9) * DAY) }

    @Test fun `each one gives one new suggestion, also when the buffer is full`() = runBlocking {
        scattered(40)
        val room = darkroom().apply { run() }
        assertEquals(14, buffer().size)
        val before = buffer().map { it.id }.toSet()
        val found = assertIs<Round.Found>(room.oneMoreRound())
        val new = buffer().single { it.id !in before }
        assertEquals(new.id, found.id)
        assertTrue(new.isReady(NOW) && new.photos.all { previews.has(it.photo) })
        assertIs<Round.Found>(room.oneMoreRound())
        assertEquals(16, buffer().size)
    }

    @Test fun `it stops after one, and an ordinary run still fills the buffer as before`() = runBlocking {
        scattered(40)
        val room = darkroom()
        assertIs<Round.Found>(room.oneMoreRound())
        assertEquals(1, buffer().size)
        room.run()
        assertEquals(14, buffer().size)
        room.run()
        assertEquals(14, buffer().size)
    }

    @Test fun `the new one opens, although others have waited longer`() = runBlocking {
        scattered(40)
        val room = darkroom().apply { run() }
        val found = assertIs<Round.Found>(room.oneMoreRound())
        val visit = Visit(room, Choice(File(folder, "freedom"))).apply { look(found.id) }
        assertEquals(found.id, (visit.place.value as Place.Look).id)

        visit.back()
        visit.openLog()
        visit.look(buffer().first { it.state == State.WAITING }.id)
        assertEquals(Place.Log, visit.place.value, "not while the user is somewhere else")
    }

    @Test fun `it says so when nothing is left`() = runBlocking {
        scattered(2)
        val room = darkroom().apply { run() }
        assertEquals(Round.Nothing, room.oneMoreRound())
        assertEquals(2, buffer().size)
        library.entries.clear()
        assertEquals(Round.Nothing, room.oneMoreRound())
    }

    @Test fun `without access it can't run`() = runBlocking {
        scattered(2)
        library.access = false
        assertEquals(Round.Stopped, darkroom().oneMoreRound())
    }

    @Test fun `a photo that can't be opened is passed over`() = runBlocking {
        for (i in 1L..3) library.add(i, NOW - (400 + i * 9) * DAY, opens = i == 1L)
        assertIs<Round.Found>(darkroom().oneMoreRound())
        assertEquals(1, buffer().size)
        assertTrue(buffer().single().isReady(NOW))
    }

    @Test fun `during an ordinary run it doesn't have to wait for the end`() = runBlocking {
        scattered(300)
        val room = darkroom()
        var round: Deferred<Round>? = null
        var isDeveloped = false
        var answer: Round? = null
        room.run { step ->
            if (step == Darkroom.Step.DEVELOPED) isDeveloped = true
            else if (round == null) {
                round = CoroutineScope(Dispatchers.Default).async { room.oneMoreRound() }
                while (!room.isRoundWanted) Thread.sleep(1)
            } else if (isDeveloped && answer == null) {
                // The run stands still here, so the answer has to come before it goes on, however slow the machine is.
                answer = runBlocking { withTimeout(10_000) { round!!.await() } }
            }
        }
        assertTrue(answer is Round.Found, "$answer")
    }
}
