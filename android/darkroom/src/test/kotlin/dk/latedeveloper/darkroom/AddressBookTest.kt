package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.Box
import dk.latedeveloper.rules.Picture
import dk.latedeveloper.rules.Sighting.Kind
import kotlinx.coroutines.test.runTest
import java.io.File
import java.nio.file.Files
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class AddressBookTest {
    private val root: File = Files.createTempDirectory("people").toFile()
    private val folder = File(root, "people")
    private val photo = Picture(1, 1, IntArray(1))
    private val box = Box(0.1, 0.2, 0.3, 0.4)

    @AfterTest fun tidy() { root.deleteRecursively() }

    /** Someone who looks only like themselves, by [number]. */
    private fun someone(number: Int, kind: Kind = Kind.PERSON) = Figure(kind, box, FloatArray(8) { if (it == number) 1f else 0.01f })

    private suspend fun AddressBook.see(name: String, vararg figures: Figure, modified: Long = 1) = look(name, modified, { figures.toList() }) { photo }

    @Test fun `nothing is opened or stored before a yes`() = runTest {
        val book = AddressBook(folder)
        assertFalse(book.look("a", 1, { error("looked") }) { error("opened") })
        assertFalse(folder.exists())
        assertTrue(book.all.value.sightings.isEmpty())
    }

    @Test fun `the same one goes in the same group, also after a restart`() = runTest {
        AddressBook(folder).run { turnOn(); see("a", someone(1), someone(2)); save() }
        val book = AddressBook(folder)
        assertTrue(book.isOn)
        assertTrue(book.see("b", someone(1), someone(1, Kind.ANIMAL)))
        val (first, second, again, animal) = book.all.value.sightings
        assertEquals(first.group, again.group)
        assertEquals(4, listOf(first, second, again, animal).map { it.id }.toSet().size)
        assertEquals(3, book.all.value.sightings.map { it.group }.toSet().size)
        assertEquals(box, book.place(again.id))
    }

    @Test fun `names are kept`() = runTest {
        AddressBook(folder).run {
            turnOn(); see("a", someone(1))
            change { it.name(it.sightings.single().group!!, "Ida", "ida") }
        }
        val book = AddressBook(folder)
        book.see("b", someone(1))
        assertEquals("Ida", book.all.value.who(book.all.value.sightings.last().id)?.name)
    }

    @Test fun `a photo is only looked at again when it is changed`() = runTest {
        val book = AddressBook(folder).apply { turnOn() }
        book.see("a", someone(1), modified = 1)
        book.see("empty", modified = 1)
        assertTrue(book.hasSeen("a", 1) && book.hasSeen("empty", 1))
        assertFalse(book.hasSeen("a", 2))
        book.see("a", someone(2), modified = 2)
        assertEquals(1, book.all.value.sightings.size)
        book.save()
        assertTrue(AddressBook(folder).run { hasSeen("a", 2) && hasSeen("empty", 1) })
    }

    @Test fun `a no deletes everything at once, also the photo being looked at`() = runTest {
        val book = AddressBook(folder).apply { turnOn() }
        book.see("a", someone(1))
        assertFalse(book.look("b", 1, { error("looked") }) { book.turnOff(); photo })
        assertFalse(book.look("b", 1, { book.turnOff(); listOf(someone(1)) }) { photo })
        assertFalse(folder.exists())
        assertFalse(book.isOn)
        // A yes that comes back in the meantime is a new start.
        book.turnOn()
        assertFalse(book.look("c", 1, { book.turnOff(); book.turnOn(); listOf(someone(1)) }) { photo })
        assertTrue(book.all.value.sightings.isEmpty())
        assertFalse(book.hasSeen("a", 1))
    }

    @Test fun `photos that are gone are forgotten`() = runTest {
        val book = AddressBook(folder).apply { turnOn() }
        book.see("a", someone(1)); book.see("b", someone(1))
        book.keepOnly(setOf("b"))
        assertEquals("b", book.all.value.sightings.single().photo)
        assertFalse(AddressBook(folder).hasSeen("a", 1))
        assertNull(book.place("gone"))
    }

    @Test fun `a photo whose names were never written is looked at again`() = runTest {
        AddressBook(folder).run { turnOn(); see("a", someone(1)); save(); see("b", someone(1)) }
        val book = AddressBook(folder)
        assertTrue(book.hasSeen("a", 1))
        assertFalse(book.hasSeen("b", 1))
    }

    private fun thing(kind: Int, box: Box) = Thing(kind, box, 0.9)

    @Test fun `a dog's face is not a person's`() {
        val picture = Picture(1000, 1000, IntArray(1_000_000))
        val face = Box(0.4, 0.4, 0.1, 0.1)
        val dog = thing(16, Box(0.3, 0.3, 0.4, 0.4))
        assertEquals(emptyList(), Figures.people(picture, listOf(face), listOf(dog)))
        assertEquals(listOf(0), Figures.people(picture, listOf(face), listOf(dog, thing(Thing.PERSON, Box(0.2, 0.2, 0.6, 0.8)))))
        assertEquals(listOf(0), Figures.people(picture, listOf(face), emptyList()))
        assertEquals(emptyList(), Figures.people(picture, listOf(Box(0.4, 0.4, 0.03, 0.03)), emptyList()))
    }

    @Test fun `only animals that are large and sure enough are compared`() {
        val picture = Picture(1000, 1000, IntArray(1_000_000))
        val cat = Box(0.1, 0.1, 0.5, 0.5)
        val things = listOf(thing(15, cat), thing(15, Box(0.8, 0.8, 0.05, 0.2)), Thing(16, cat, 0.2), thing(Thing.PERSON, cat), thing(2, cat))
        assertEquals(listOf(cat), Figures.animals(picture, things))
    }

    @Test fun `an animal is cut out of its photo`() {
        val picture = Picture(4, 4, IntArray(16) { it })
        assertEquals(listOf(6, 7, 10, 11), picture.part(Box(0.5, 0.25, 0.5, 0.5)).argb.toList())
        assertEquals(1, picture.part(Box(0.99, 0.99, 0.01, 0.01)).argb.size)
    }
}
