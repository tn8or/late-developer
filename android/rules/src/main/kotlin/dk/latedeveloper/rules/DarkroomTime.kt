package dk.latedeveloper.rules

/**
 * How long the user gets with one find before the next. He works ahead whenever there is power,
 * but what is ready is only brought out once a day.
 */
object DarkroomTime {
    /** [opens] is when it may be shown, in seconds since 1970. Now, or later. */
    data class Next(val suggestion: Suggestion, val opens: Long)

    /** One on the drying line. [clarity] goes from 0, too dark to make out, to 1, developed. */
    data class Hanging(val suggestion: Suggestion, val clarity: Double)

    /** The most on the line. */
    private const val ON_THE_LINE = 3

    /**
     * The find to bring out next, and when. Null if nothing is ready. Leaves out what was shown already.
     * [taken] is when the first photo was taken, in seconds since 1970. One that [waits] for names only comes if there is no other.
     */
    fun next(suggestions: List<Suggestion>, now: Moment, waits: (Suggestion) -> Boolean = { false }, taken: (Suggestion) -> Long?): Next? {
        val queue = queue(suggestions, now, waits, taken)
        // Nobody waits for what they asked for themselves.
        queue.lastOrNull { it.kind == Kind.ASKED }?.let { return Next(it, now.seconds) }
        return queue.firstOrNull()?.let { Next(it, opens(suggestions, now)) }
    }

    /**
     * What hangs up to dry while the user waits, the next one first. Empty when nobody has to wait.
     * Each is a day clearer than the one behind it, so it goes on from there when the first is taken down.
     */
    fun line(suggestions: List<Suggestion>, now: Moment, waits: (Suggestion) -> Boolean = { false }, taken: (Suggestion) -> Long?): List<Hanging> {
        val opens = next(suggestions, now, waits, taken)?.opens ?: return emptyList()
        val shown = lastShown(suggestions, now) ?: return emptyList()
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

    /** The next day, and not right after a late evening. */
    private fun opens(suggestions: List<Suggestion>, now: Moment): Long {
        val shown = lastShown(suggestions, now) ?: return now.seconds
        val nextDay = shown - Moment(shown, now.offset).secondOfDay + DAY
        return maxOf(now.seconds, nextDay, shown + Proposals.DARKROOM_HOURS * HOUR)
    }

    /** A clock that was set back must not keep him waiting. */
    private fun lastShown(suggestions: List<Suggestion>, now: Moment): Long? =
        suggestions.filter { it.kind != Kind.ASKED }.mapNotNull { it.shownAt }.filter { it <= now.seconds }.maxOrNull()

    /** When he chose the latest of those the user has seen. Not when it was seen, as photos may have been taken in between. */
    private fun lastChoice(suggestions: List<Suggestion>): Long? =
        suggestions.filter { it.kind != Kind.ASKED && it.shownAt != null }.maxOfOrNull { it.createdAt }
}
