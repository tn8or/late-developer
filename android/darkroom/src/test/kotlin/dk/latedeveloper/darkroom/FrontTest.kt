package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.Balance
import dk.latedeveloper.rules.Kind
import dk.latedeveloper.rules.Language
import dk.latedeveloper.rules.Moment
import dk.latedeveloper.rules.Recipe
import dk.latedeveloper.rules.StyleName
import dk.latedeveloper.rules.Suggestion
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class FrontTest {
    private val now = Moment(1_798_300_000L, 3600)
    private val lastJuly = Moment(1_784_100_000L, 7200)
    private val recipe = Recipe(balance = Balance(0.0, 0.2, 1.0, 1.0, 1.0), style = StyleName.MUTED.style)

    private fun ready(id: String, created: Long, kind: Kind = Kind.SINGLE, photos: List<String> = listOf(id)) =
        photos.fold(Suggestion.new(id, kind, photos, created, "phone")) { s, photo -> s.developed(photo, recipe, created)!! }

    @Test fun `what was opened and not decided on comes first, then the next find when its time has come`() {
        val undeveloped = Suggestion.new("new", Kind.SINGLE, listOf("x"), 1, "phone")
        val old = ready("old", 10)
        val young = ready("young", 20)
        assertEquals("old", Front.next(listOf(undeveloped, young, old), Moment(100)) { null }?.id)
        assertEquals("young", Front.next(listOf(undeveloped, young.shown(50)!!, old), Moment(100)) { null }?.id)
        assertNull(Front.next(listOf(young.shown(50)!!.decided(emptySet(), 60)!!, old), Moment(100)) { null })
        assertNull(Front.next(listOf(undeveloped), Moment(100)) { null })
    }

    @Test fun `the words for one photo and for a series`() {
        assertEquals(Words("Found one from last July.", "Lifted the shadows a bit."), Front.words(ready("a", 1), lastJuly, now, Language.ENGLISH, emptyList()))
        assertEquals(Words("Found that trip from last July.", "Three of them."), Front.words(ready("a", 1, Kind.TRIP, listOf("a", "b", "c")), lastJuly, now, Language.ENGLISH, emptyList()))
        assertEquals(Words("Fandt et billede fra sidste juli.", "Løftede skyggerne lidt."), Front.words(ready("a", 1), lastJuly, now, Language.DANISH, emptyList()))
        assertEquals(Words("Fandt den der tur fra sidste juli.", "Tre billeder."), Front.words(ready("a", 1, Kind.TRIP, listOf("a", "b", "c")), lastJuly, now, Language.DANISH, emptyList()))
    }

    @Test fun `the next photo with the same change gets another line, and keeps it once it is opened`() {
        val first = ready("a", 1).shown(50)!!
        val next = ready("b", 2)
        fun line(item: Suggestion) = Front.words(item, lastJuly, now, Language.DANISH, listOf(first, item)).line
        assertEquals("Løftede skyggerne lidt.", line(first))
        assertEquals("Lukkede lidt lys ind i skyggerne.", line(next))
        assertEquals(line(next), line(next.shown(60)!!))
    }

    @Test fun `a series is judged one photo at a time`() {
        var review = Review(listOf("a", "b", "c")).keep()
        assertEquals("b", review.current)
        review = review.bin()
        assertEquals("c", review.current)
        assertEquals(false, review.isDone)
        review = review.keepRest()
        assertEquals(true, review.isDone)
        assertEquals(setOf("a", "c"), review.kept)
        review = review.putOneBack()
        assertEquals("b", review.current)
        assertEquals(false, review.isDone)
        assertEquals(setOf("a", "b", "c"), review.keep().kept)
    }

    @Test fun `after the last photo it goes back to the one that was skipped`() {
        val review = Review(listOf("a", "b", "c")).look("c").keep()
        assertEquals("a", review.current)
        assertEquals("b", review.keep().current)
    }
}
