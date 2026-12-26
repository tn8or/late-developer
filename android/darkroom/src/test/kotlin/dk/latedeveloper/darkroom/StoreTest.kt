package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.Kind
import dk.latedeveloper.rules.State
import dk.latedeveloper.rules.Suggestion
import java.io.File
import kotlin.io.path.createTempDirectory
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class StoreTest {
    private val folder = createTempDirectory().toFile()
    @AfterTest fun clean() { folder.deleteRecursively() }

    private fun suggestion(id: String) = Suggestion.new(id, Kind.SINGLE, listOf("p-$id"), 100, "phone")
    private fun looked(id: Long, score: Double = 1.0) = LookedAt(id, 5, 6, "key-$id", 7, 3600, score = score, look = "ff", measured = List(8) { 0.5 })

    @Test fun `the buffer survives a restart`() {
        Shelf(folder).apply { add(suggestion("a")); add(suggestion("b")) }
        assertEquals(setOf("a", "b"), Shelf(folder).all.value.map { it.id }.toSet())
    }

    @Test fun `a step the rules refuse changes nothing`() {
        val shelf = Shelf(folder).apply { add(suggestion("a")) }
        assertNull(shelf.change("a") { it.saved(200) })
        assertNull(shelf.change("missing") { it })
        assertEquals(State.WAITING, Shelf(folder).all.value.single().state)
    }

    @Test fun `files from a newer version or half a file are left alone`() {
        Shelf(folder).add(suggestion("a"))
        val newer = File(folder, "newer.json").apply { writeText("""{"version": 99, "surprise": true}""") }
        val broken = File(folder, "broken.json").apply { writeText("""{"versi""") }
        assertEquals(listOf("a"), Shelf(folder).all.value.map { it.id })
        assertTrue(newer.exists() && broken.exists())
    }

    @Test fun `the later look at a photo counts, and half a line at the end is skipped`() {
        val file = File(folder, "looked.jsonl")
        LookBook(file).apply { add(listOf(looked(1), looked(2))); add(listOf(looked(1, score = 9.0))) }
        file.appendText("""{"mediaId": 3, "mod""")
        val book = LookBook(file)
        assertEquals(mapOf(1L to 9.0, 2L to 1.0), book.all.associate { it.mediaId to it.score })
        book.add(listOf(looked(4)))
        assertEquals(setOf(1L, 2L, 4L), LookBook(file).all.map { it.mediaId }.toSet())
    }

    @Test fun `photos that are gone are forgotten`() {
        val file = File(folder, "looked.jsonl")
        LookBook(file).apply { add(listOf(looked(1), looked(2))); keepOnly { it == 2L } }
        assertEquals(listOf(2L), LookBook(file).all.map { it.mediaId })
    }

    @Test fun `what it has learned is remembered, and the device keeps its name`() {
        val file = File(folder, "notes.json")
        val notes = Notes(file)
        notes.change { it.copy(taste = mapOf("style.warm" to 0.1), reasons = mapOf("a" to "best")) }
        assertEquals(notes.current, Notes(file).current)
        assertTrue(notes.current.device.isNotEmpty())
    }
}
