package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.Box
import dk.latedeveloper.rules.DAY
import dk.latedeveloper.rules.Language
import dk.latedeveloper.rules.Moment
import dk.latedeveloper.rules.Proposals
import dk.latedeveloper.rules.Sighting.Kind
import dk.latedeveloper.rules.State
import kotlinx.coroutines.runBlocking
import java.io.File
import kotlin.io.path.createTempDirectory
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** The people and animals, from the yes to the list. */
class PeopleTest {
    private val folder = createTempDirectory().toFile()
    private val library = FakeLibrary()
    private var now = NOW
    private var made = 0
    private var closed = 0
    /** Who is in a photo, by its place in the order they are looked at. */
    private var inPhoto: (Int) -> List<Int> = { listOf(1) }
    private var looks = 0
    private var kind = Kind.ANIMAL

    private inner class Fake : Recogniser {
        init { made++ }
        override fun figures(picture: dk.latedeveloper.rules.Picture) =
            inPhoto(looks++).map { who -> Figure(kind, Box(0.4, 0.4, 0.2, 0.2), FloatArray(8) { if (it == who) 1f else 0.01f }) }
        override fun close() { closed++ }
    }

    private val room = Darkroom(
        library, FakeEyes(), FakeAlbum(), FakePreviews(), folder, clock = { Moment(now, 0) }, seed = { 7uL },
        people = AddressBook(File(folder, "people")), recogniser = { Fake() },
    )
    private val visit = Visit(room, Choice(File(folder, "freedom")))
    private val people get() = room.people.all.value

    @AfterTest fun clean() { folder.deleteRecursively() }

    private fun photos(count: Int) { for (i in 1L..count) library.add(i, NOW - (400 + i * 9) * DAY) }

    private fun met(count: Int = 6) = runBlocking { photos(count); visit.meetPeople(); room.run() }

    @Test fun `nobody is looked for before a yes`() = runBlocking {
        photos(6)
        room.run()
        assertEquals(0, made)
        assertFalse(File(folder, "people").exists())
        visit.meetPeople()
        room.run()
        assertEquals(6, people.sightings.size)
        assertEquals(1 to 1, made to closed)
        room.run()
        assertEquals("nothing new, so no models are loaded", 1, made)
    }

    private fun assertEquals(why: String, expected: Any, actual: Any) = assertEquals(expected, actual, why)

    @Test fun `photos that are gone are forgotten`() = runBlocking {
        met()
        library.entries.remove(1)
        room.run()
        assertEquals(5, people.sightings.size)
    }

    @Test fun `someone new gets a name, and it can be undone`() = runBlocking {
        met()
        visit.openPeople()
        visit.ask()
        assertIs<Place.Who>(visit.place.value)
        visit.name("  ")
        assertIs<Place.Who>(visit.place.value)
        visit.name(" Nougat ")
        assertTrue(assertIs<Place.Met>(visit.place.value).isNew)
        assertEquals(listOf("Nougat"), people.known.map { it.name })
        visit.undoMeeting()
        assertIs<Place.Who>(visit.place.value)
        assertTrue(people.known.isEmpty())
        visit.name("Nougat")
        visit.back()
        assertEquals(Place.People, visit.place.value)
        assertEquals(6, room.people.faces(people.known.single().id).size)
    }

    @Test fun `the line names who is there, and the notification doesn't`() = runBlocking {
        met()
        visit.ask(); visit.name("N. Nougat")
        val next = assertNotNull(room.next())
        val title = assertNotNull(room.words(next, Language.ENGLISH)).title
        assertTrue(" with N. Nougat from " in title && title.endsWith("."), title)
        assertFalse("Nougat" in assertNotNull(room.tell(Language.ENGLISH)).title)
        visit.openForget(null); visit.forget()
        assertFalse("Nougat" in assertNotNull(room.words(next, Language.ENGLISH)).title)
    }

    @Test fun `you know them already`() = runBlocking {
        inPhoto = { listOf(1 + it % 2) }
        met(10)
        visit.ask(); visit.name("Nougat"); visit.back()
        visit.ask(); visit.knowThem()
        assertIs<Place.WhichOne>(visit.place.value)
        visit.back()
        assertIs<Place.Who>(visit.place.value)
        visit.knowThem()
        visit.join(people.known.single().id)
        assertFalse(assertIs<Place.Met>(visit.place.value).isNew)
        assertEquals(10, room.people.faces(people.known.single().id).size)
        visit.undoMeeting()
        assertEquals(5, room.people.faces(people.known.single().id).size)
    }

    @Test fun `not now waits, and never is never`() = runBlocking {
        met()
        visit.ask(); visit.notNow()
        assertEquals(Place.People, visit.place.value)
        val today = NOW / DAY
        assertEquals(emptyList(), people.toAskAbout(today + 1, byItself = true))
        visit.ask()
        assertIs<Place.Who>(visit.place.value, "the user went there to be asked")
        visit.neverAsk()
        now += 400 * DAY
        visit.ask()
        assertEquals(Place.People, visit.place.value)
    }

    @Test fun `he asks by himself after a decision, once a day`() = runBlocking {
        kind = Kind.PERSON
        met(12)
        suspend fun decide() { visit.look(); visit.bin(); visit.moveOn() }
        decide()
        assertTrue(assertIs<Place.Who>(visit.place.value).isOnTheWay)
        visit.back()
        assertEquals(Place.Front, visit.place.value)
        decide()
        assertEquals(Place.Front, visit.place.value)
        now += 2 * DAY
        decide()
        assertEquals(Place.Front, visit.place.value, "no answer is a not now")
        now += Proposals.ASK_AGAIN_DAYS * DAY
        decide()
        assertIs<Place.Who>(visit.place.value)
        Unit
    }

    @Test fun `five new faces a day are enough, and the rest come the next day`() = runBlocking {
        kind = Kind.PERSON
        inPhoto = { (0..6).toList() }
        met(12)
        suspend fun decide() { visit.look(); visit.bin(); visit.moveOn() }
        decide()
        for (number in 1..5) {
            val who = assertIs<Place.Who>(visit.place.value)
            assertEquals(number to 5, who.number to who.count)
            when (number) { 1 -> { visit.name("Ida"); visit.goOn() }; 2 -> visit.neverAsk(); else -> visit.notNow() }
        }
        assertEquals(Place.Front, visit.place.value)
        now += 2 * DAY
        visit.look()
        val who = assertIs<Place.Who>(visit.place.value, "now he knows somebody, so he asks before he shows it")
        assertEquals(1 to 2, who.number to who.count)
        assertEquals(Place.Who.Hint.SEVERAL, who.hint)
        visit.back()
        assertEquals(who.before, assertIs<Place.Look>(visit.place.value).id)
        now += 2 * DAY
        visit.bin(); visit.moveOn()
        assertEquals(Place.Front, visit.place.value, "everyone has been asked about")
        visit.look()
        assertIs<Place.Look>(visit.place.value)
        Unit
    }

    @Test fun `a photo with too many new faces waits a day, and then it comes right after the last name`() = runBlocking {
        kind = Kind.PERSON
        inPhoto = { if (it % 2 == 0) (0..6).toList() else listOf(0) }
        met(12)
        val crowded = people.sightings.groupBy { it.photo }.filterValues { it.size == 7 }.keys
        visit.ask(); visit.name("Ida"); visit.back(); visit.back(); visit.back()
        assertEquals(Place.Front, visit.place.value)
        val waiting = room.shelf.all.value.filter { it.state == State.WAITING }.map { find -> find.photos.any { it.photo in crowded } }
        assertEquals(setOf(true, false), waiting.toSet())

        val today = assertNotNull(room.next())
        assertTrue(today.photos.none { it.photo in crowded })
        visit.look()
        repeat(5) {
            assertEquals(Place.Who.Hint.ONE, assertIs<Place.Who>(visit.place.value).hint)
            visit.notNow()
        }
        assertEquals(today.id, assertIs<Place.Look>(visit.place.value).id)
        visit.bin(); visit.moveOn()
        assertEquals(Place.Front, visit.place.value, "he has asked enough today")

        // Only one is left, so now a crowded one can come.
        now += DAY
        val next = room.shelf.all.value.first { find -> find.state == State.WAITING && find.photos.any { it.photo in crowded } }
        visit.look(next.id)
        val asked = assertIs<Place.Who>(visit.place.value)
        assertEquals(Place.Who.Hint.LAST, asked.hint)
        visit.name("Bo")
        visit.goOn()
        val shown = assertIs<Place.Look>(visit.place.value)
        assertEquals(asked.before, shown.id)
        assertTrue(shown.review.photos.any { it in crowded })
    }

    @Test fun `about an animal he only asks by himself with a name to suggest`() = runBlocking {
        met(12)
        suspend fun decide() { visit.look(); visit.bin(); visit.moveOn() }
        decide()
        assertEquals(Place.Front, visit.place.value)
        visit.ask()
        val asked = assertIs<Place.Who>(visit.place.value)
        for (face in asked.faces.drop(2)) visit.leaveOut(face)
        visit.name("Kiks")
        val kiks = people.known.single()
        assertEquals(asked.faces.take(2).toSet(), room.people.faces(kiks.id).map { it.id }.toSet())
        visit.back()
        now += 2 * DAY   // for the next find, also if he skips a day
        visit.look()
        // If it is one of the two with a name, there is nobody to ask about before it, and he asks after it.
        if (visit.place.value is Place.Look) { visit.bin(); visit.moveOn() }
        val again = assertIs<Place.Who>(visit.place.value)
        assertEquals(listOf(kiks), people.likely(again.group))
        assertEquals(10, again.faces.size)
        visit.join(kiks.id)
        assertEquals(12, room.people.faces(kiks.id).size)
        visit.undoMeeting()
        assertEquals(2, room.people.faces(kiks.id).size)
    }

    @Test fun `there is always one left to ask about`() = runBlocking {
        met()
        visit.ask()
        for (face in assertIs<Place.Who>(visit.place.value).faces) visit.leaveOut(face)
        val who = assertIs<Place.Who>(visit.place.value)
        assertEquals(1, who.agreed.size)
        visit.leaveOut(who.leftOut.first())
        assertEquals(2, assertIs<Place.Who>(visit.place.value).agreed.size)
    }

    @Test fun `someone hidden is not suggested`() = runBlocking {
        inPhoto = { if (it < 6) listOf(1) else emptyList() }
        met(12)
        visit.ask(); visit.name("Nougat")
        val id = people.known.single().id
        visit.hide(id, true)
        val hidden = people.hiddenPhotos
        assertEquals(6, hidden.size)
        fun shown() = room.shelf.all.value.filter { it.state == State.WAITING }.flatMap { it.photos }.map { it.photo }
        assertTrue(shown().none { it in hidden })
        room.run()
        assertTrue(shown().none { it in hidden })
        visit.hide(id, false)
        room.run()
        assertTrue(shown().any { it in hidden })
    }

    @Test fun `that's not them`() = runBlocking {
        met()
        visit.ask(); visit.name("Nougat")
        val nougat = people.known.single()
        visit.notThem(room.people.faces(nougat.id).first().id, nougat.id)
        assertEquals(5, room.people.faces(nougat.id).size)
    }

    @Test fun `that's not them, right on the photo`() = runBlocking {
        met()
        visit.ask(); visit.name("Nougat"); visit.back(); visit.back(); visit.back()
        visit.look()
        val at = assertIs<Place.Look>(visit.place.value)
        val photo = at.review.current
        fun named() = people.named(photo, assertIs<Place.Look>(visit.place.value).corrected)
        val one = named().single()
        visit.correct(one.sighting, one.someone.id)
        assertTrue(named().single().isCorrected)
        assertNull(people.who(one.sighting))
        visit.correct(one.sighting, one.someone.id)
        assertEquals(listOf(one), named())
        visit.correct(one.sighting, one.someone.id)
        visit.back()
        assertTrue(people.named(photo).isEmpty())
        assertEquals(5, room.people.faces(one.someone.id).size)
    }

    @Test fun `one more round knows who is in the photo before it is shown`() = runBlocking {
        photos(6)
        visit.meetPeople()
        val id = assertIs<Round.Found>(room.oneMoreRound()).id
        assertEquals(room.shelf[id]!!.photos.map { it.photo }.toSet(), people.sightings.map { it.photo }.toSet())
        assertEquals(1 to 1, made to closed)
    }

    @Test fun `those in the finds come first only while the user is there`() = runBlocking {
        photos(6)
        visit.meetPeople()
        /** How many are developed when he first looks for somebody. */
        suspend fun developed(): Int {
            var count = -1
            inPhoto = { if (count < 0) count = room.shelf.all.value.sumOf { find -> find.photos.count { it.recipe != null } }; listOf(1) }
            room.run()
            return count
        }
        assertTrue(developed() > 0)
        room.people.turnOff(); visit.meetPeople()
        room.shelf.all.value.forEach { room.decide(it.id, emptySet()) }
        for (i in 11L..16L) library.add(i, NOW - (900 + i * 9) * DAY)
        visit.arrive()
        val before = room.shelf.all.value.sumOf { find -> find.photos.count { it.recipe != null } }
        assertEquals(before, developed())
    }

    @Test fun `who is this, right on the photo, and back to it`() = runBlocking {
        met()
        visit.look()
        val at = assertIs<Place.Look>(visit.place.value)
        val photo = at.review.current
        val one = people.strangers(photo).single()
        visit.askAbout(one.sighting)
        val who = assertIs<Place.Who>(visit.place.value)
        assertEquals(one.sighting, who.faces.first())
        assertEquals(6, who.faces.size)
        visit.back()
        assertEquals(at, visit.place.value)

        visit.askAbout(one.sighting)
        who.faces.drop(1).forEach { visit.leaveOut(it) }
        visit.name("Nougat")
        visit.goOn()
        assertEquals(at, visit.place.value)
        assertEquals("Nougat", people.named(photo).single().someone.name)

        val other = people.sightings.first { it.photo != photo }
        assertEquals(listOf("Nougat"), people.strangers(other.photo).single().likely.map { it.name })
    }

    @Test fun `forgetting one name, and everyone`() = runBlocking {
        met()
        visit.ask(); visit.name("Nougat")
        visit.openForget(people.known.single().id)
        visit.forget()
        assertEquals(Place.People, visit.place.value)
        assertTrue(people.known.isEmpty())
        assertEquals(emptyList(), people.toAskAbout(NOW / DAY, byItself = true))
        visit.openForget(null)
        visit.back()
        assertTrue(people.isOn)
        visit.openForget(null)
        visit.forget()
        assertFalse(people.isOn)
        assertFalse(File(folder, "people").exists())
        val before = made
        room.run()
        assertEquals(before, made)
    }

    @Test fun `a portrait is square, also at the edge`() = runBlocking {
        met()
        val portrait = assertNotNull(room.portrait(people.sightings.first().id))
        assertEquals(portrait.width, portrait.height)
        assertNull(room.portrait("nobody"))
        val corner = drawn(100, 60) { _, _ -> 0 }.portrait(Box(0.9, 0.9, 0.1, 0.1))
        assertTrue(corner.width in 12..14 && corner.height in 12..14, "${corner.width} x ${corner.height}")
    }

    @Test fun `back from the list is the log`() = runBlocking {
        visit.openPeople()
        visit.back()
        assertEquals(Place.Log, visit.place.value)
    }
}
