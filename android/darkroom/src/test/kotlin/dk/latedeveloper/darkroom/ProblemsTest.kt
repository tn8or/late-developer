package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.ErrorReport
import kotlinx.coroutines.runBlocking
import java.io.File
import java.io.IOException
import kotlin.io.path.createTempDirectory
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** The newest error, which the user can send to the developer. */
class ProblemsTest {
    private val folder = createTempDirectory().toFile()
    private val file = File(folder, "problem.json")
    private val sent = mutableListOf<ErrorReport>()

    private fun problems() = Problems(file) { ErrorReport.of(it, "samsung SM-S942B", "17", "0.1", "12") }
    private fun Problems.press(works: Boolean = true) = runBlocking { send(newest.value!!.report) { sent += it; works } }

    @AfterTest fun tidy() { folder.deleteRecursively() }

    @Test fun `the newest is kept after a restart, and nothing is sent by itself`() {
        assertNull(problems().newest.value)
        problems().apply { note("one"); note("two") }
        assertEquals("two", problems().newest.value?.report?.text)
        assertTrue(sent.isEmpty())
    }

    @Test fun `it is sent once, also after a restart and when it happens again`() {
        problems().apply { note("one"); press(); press() }
        problems().apply { note("one"); press() }
        assertEquals(listOf("one"), sent.map { it.text })
        problems().apply { note("two"); assertEquals(Problem.Sending.NO, newest.value?.sending); press() }
        assertEquals(listOf("one", "two"), sent.map { it.text })
    }

    @Test fun `one that doesn't get through can be sent again`() {
        val problems = problems().apply { note("one"); press(works = false) }
        assertEquals(Problem.Sending.FAILED, problems.newest.value?.sending)
        problems.press()
        assertEquals(Problem.Sending.SENT, problems.newest.value?.sending)
    }

    @Test fun `a new one while the last is on its way isn't taken for sent, and only what was seen is sent`() = runBlocking {
        val problems = problems().apply { note("one") }
        val seen = problems.newest.value!!.report
        problems.send(seen) { problems.note("two"); true }
        assertEquals("two" to Problem.Sending.NO, problems.newest.value!!.let { it.report.text to it.sending })
        problems.send(seen) { sent += it; true }
        assertTrue(sent.isEmpty())
    }

    @Test fun `a full phone doesn't stop it`() {
        folder.deleteRecursively()
        folder.writeText("not a folder")
        assertEquals("one", problems().apply { note("one") }.newest.value?.report?.text)
    }

    private class ErrnoException(message: String) : Exception(message)

    @Test fun `it names the error and the place, never the message`() {
        fun name(e: Throwable) = Problems.name(e).replace(Regex(":\\d+$"), "")
        assertEquals("IOException at ProblemsTest.kt", name(IOException("/Pictures/IMG_1.jpg")))
        assertEquals("IOException from SecurityException at ProblemsTest.kt", name(IOException(SecurityException("/Pictures/IMG_1.jpg"))))
        val code = Problems.name(IOException("x", ErrnoException("write failed: ENOSPC (No space left on device)")))
        assertTrue("ErrnoException ENOSPC" in code, code)
        assertTrue("EIFFEL" !in Problems.name(IOException("x", ErrnoException("/EIFFEL.jpg: open failed: ENOENT"))))
    }
}
