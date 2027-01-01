package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.Caption
import dk.latedeveloper.rules.DarkroomTime
import dk.latedeveloper.rules.Language
import dk.latedeveloper.rules.Moment
import dk.latedeveloper.rules.State
import dk.latedeveloper.rules.Suggestion

/** The [line] says how many there are, and is empty for a single photo. */
data class Words(val title: String, val line: String)

/** What the user meets first. */
object Front {
    /** The one to show: opened and not decided on, or else the next find, if its time has come. [film] is from [DarkroomTime.film]. */
    fun next(all: List<Suggestion>, now: Moment, film: Int = 0, waits: (Suggestion) -> Boolean = { false }, taken: (Suggestion) -> Long?): Suggestion? =
        all.filter { it.state == State.SHOWN }.minByOrNull { it.shownAt ?: 0 }
            ?: DarkroomTime.next(all, now, film, waits, taken)?.takeIf { it.opens <= now.seconds }?.suggestion

    /** [people] are the names of those who are in it. With [stays] it can be read on another day, see [Caption.found]. */
    fun words(
        item: Suggestion, taken: Moment, now: Moment, language: Language, people: List<String> = emptyList(), stays: Boolean = false,
    ): Words {
        val developed = item.photos.count { it.recipe != null }
        val found = Caption.found(item.kind, taken, now, developed, people = people, language = language, stays = stays)
        if (!item.kind.isSeries) return Words(found, "")
        // "Found that trip from last July. Five of them." The last one, because a name can have a full stop in it.
        return Words(found.substringBeforeLast(". ") + ".", found.substringAfterLast(". "))
    }
}

/** Going through a series. What is kept is saved on the way, but nothing is final until it is handed to [Darkroom.decide]. */
data class Review(val photos: List<String>, val verdicts: Map<String, Boolean> = emptyMap(), val current: String = photos.first()) {
    val kept: Set<String> get() = verdicts.filterValues { it }.keys
    val binned: Set<String> get() = verdicts.filterValues { !it }.keys
    val isDone: Boolean get() = verdicts.size == photos.size

    fun look(photo: String) = copy(current = photo)
    fun keep() = judge(true)
    fun bin() = judge(false)
    fun keepRest() = copy(verdicts = photos.associateWith { verdicts[it] ?: true })

    /** Asks about the first binned photo again. */
    fun putOneBack(): Review {
        val back = photos.firstOrNull { verdicts[it] == false } ?: return this
        return copy(verdicts = verdicts - back, current = back)
    }

    private fun judge(keep: Boolean): Review {
        val next = verdicts + (current to keep)
        val at = photos.indexOf(current)
        // The next one without an answer, from here to the end and then from the start.
        val left = (photos.drop(at + 1) + photos.take(at)).firstOrNull { it !in next }
        return copy(verdicts = next, current = left ?: current)
    }
}
