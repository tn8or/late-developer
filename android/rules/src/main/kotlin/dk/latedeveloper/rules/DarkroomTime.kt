package dk.latedeveloper.rules

/**
 * How long the user gets with one find before the next. He works ahead whenever there is power, but what is ready
 * is only brought out when he feels like it: most often the next day. Taking photos helps.
 */
object DarkroomTime {
    enum class Mood {
        ORDINARY,
        /** Skips today. */
        LAZY,
        /** Brings another the same day. */
        GOOD,
        /** The user has filled a roll of film, so he brings another the same day. */
        FILM,
    }

    /** [opens] is when it may be shown, in seconds since 1970. Now, or later. [mood] is why it is then. */
    data class Next(val suggestion: Suggestion, val opens: Long, val mood: Mood = Mood.ORDINARY)

    /** One on the drying line. [clarity] goes from 0, too dark to make out, to 1, developed. */
    data class Hanging(val suggestion: Suggestion, val clarity: Double)

    /** The most on the line. */
    private const val ON_THE_LINE = 3

    /**
     * The find to bring out next, and when. Null if nothing is ready. Leaves out what was shown already.
     * [film] is from the function of that name. [taken] is when the first photo was taken, in seconds since 1970.
     * One that [waits] for names only comes if there is no other.
     */
    fun next(suggestions: List<Suggestion>, now: Moment, film: Int, waits: (Suggestion) -> Boolean = { false }, taken: (Suggestion) -> Long?): Next? {
        val queue = queue(suggestions, now, waits, taken)
        // Nobody waits for what they asked for themselves.
        queue.lastOrNull { it.kind == Kind.ASKED }?.let { return Next(it, now.seconds) }
        val (opens, mood) = opens(suggestions, now, film)
        return queue.firstOrNull()?.let { Next(it, opens, mood) }
    }

    /**
     * What hangs up to dry while the user waits, the next one first. Empty when nobody has to wait.
     * Each is a day clearer than the one behind it, so it goes on from there when the first is taken down.
     */
    fun line(suggestions: List<Suggestion>, now: Moment, film: Int, waits: (Suggestion) -> Boolean = { false }, taken: (Suggestion) -> Long?): List<Hanging> {
        val opens = next(suggestions, now, film, waits, taken)?.opens ?: return emptyList()
        val shown = lastShown(suggestions, now)?.shownAt ?: return emptyList()
        if (opens <= now.seconds) return emptyList()
        val waited = (now.seconds - shown).toDouble() / (opens - shown)
        return queue(suggestions, now, waits, taken).take(ON_THE_LINE).mapIndexed { place, it -> Hanging(it, (waited + ON_THE_LINE - 1 - place) / ON_THE_LINE) }
    }

    /** The ones with new photos, and then the others. Those that have waited the longest come first. */
    private fun queue(suggestions: List<Suggestion>, now: Moment, waits: (Suggestion) -> Boolean, taken: (Suggestion) -> Long?): List<Suggestion> {
        val since = lastChoice(suggestions) ?: Long.MAX_VALUE
        val (new, old) = suggestions.filter { it.isReady(now.seconds) }.sortedWith(compareBy({ it.createdAt }, { it.id }))
            .partition { (taken(it) ?: Long.MIN_VALUE) > since }
        val (waiting, free) = (new + old).partition(waits)
        return free + waiting
    }

    /** He starts from the photos taken after this. Null if one of those is waiting already, or he has never shown anything. */
    fun newSince(suggestions: List<Suggestion>, taken: (Suggestion) -> Long?): Long? {
        val since = lastChoice(suggestions) ?: return null
        val hasNew = suggestions.any { it.state == State.WAITING && it.kind != Kind.ASKED && (taken(it) ?: Long.MIN_VALUE) > since }
        return if (hasNew) null else since
    }

    /**
     * How many photos the user has taken since the last find was shown. [photos] is when each in the library was taken,
     * without screenshots. A burst counts as one.
     */
    fun film(suggestions: List<Suggestion>, now: Moment, photos: List<Long>): Int {
        val shown = lastShown(suggestions, now)?.shownAt ?: return 0
        val times = photos.filter { it > shown && it <= now.seconds }.sorted()
        return times.indices.count { it == 0 || times[it] - times[it - 1] > Proposals.BURST_SECONDS }
    }

    /** Normally the next day, and not right after a late evening. */
    private fun opens(suggestions: List<Suggestion>, now: Moment, film: Int): Pair<Long, Mood> {
        val find = lastShown(suggestions, now) ?: return now.seconds to Mood.ORDINARY
        val shown = find.shownAt!!
        val last = Moment(shown, now.offset)
        val tomorrow = shown - last.secondOfDay + DAY
        val rested = shown + Proposals.DARKROOM_HOURS * HOUR
        val thatDay = suggestions.count { one -> one.kind != Kind.ASKED && one.shownAt?.let { it <= now.seconds && Moment(it, now.offset).day == last.day } == true }
        val rolled = moodAfter(find.id)
        val isFull = film >= Proposals.FILM_PHOTOS
        if ((isFull || rolled == Mood.GOOD) && thatDay < Proposals.FINDS_A_DAY) {
            return maxOf(now.seconds, shown + Proposals.SOON_HOURS * HOUR) to if (isFull) Mood.FILM else Mood.GOOD
        }
        if (rolled == Mood.LAZY && film < Proposals.FILM_WAKES) {
            // Nobody can tell until the day he would have come.
            return maxOf(now.seconds, tomorrow + DAY, rested) to if (now.day > last.day) Mood.LAZY else Mood.ORDINARY
        }
        return maxOf(now.seconds, tomorrow, rested) to Mood.ORDINARY
    }

    /** Rolled from the find that was shown last, so it is the same every time, and on all of the user's devices. */
    private fun moodAfter(id: String): Mood {
        // FNV-1a.
        val seed = id.encodeToByteArray().fold(0xcbf29ce484222325uL) { hash, byte -> (hash xor byte.toUByte().toULong()) * 0x100000001b3uL }
        val roll = SeededRandom(seed).nextDouble()
        return if (roll < Proposals.MOOD_GOOD) Mood.GOOD else if (roll < Proposals.MOOD_GOOD + Proposals.MOOD_LAZY) Mood.LAZY else Mood.ORDINARY
    }

    /** A clock that was set back must not keep him waiting. */
    private fun lastShown(suggestions: List<Suggestion>, now: Moment): Suggestion? =
        suggestions.filter { find -> find.kind != Kind.ASKED && find.shownAt?.let { it <= now.seconds } == true }
            .maxWithOrNull(compareBy({ it.shownAt }, { it.id }))

    /** When he chose the latest of those the user has seen. Not when it was seen, as photos may have been taken in between. */
    private fun lastChoice(suggestions: List<Suggestion>): Long? =
        suggestions.filter { it.kind != Kind.ASKED && it.shownAt != null }.maxOfOrNull { it.createdAt }
}
