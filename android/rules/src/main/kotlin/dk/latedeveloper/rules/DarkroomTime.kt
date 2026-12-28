package dk.latedeveloper.rules

/**
 * How long the user gets with one find before the next. He works ahead whenever there is power,
 * but what is ready is only brought out once a day.
 */
object DarkroomTime {
    /** [opens] is when it may be shown, in seconds since 1970. Now, or later. */
    data class Next(val suggestion: Suggestion, val opens: Long)

    /**
     * The find to bring out next, and when. Null if nothing is ready. Leaves out what was shown already.
     * [taken] is when the first photo was taken, in seconds since 1970.
     */
    fun next(suggestions: List<Suggestion>, now: Moment, taken: (Suggestion) -> Long?): Next? {
        val ready = suggestions.filter { it.isReady(now.seconds) }.sortedWith(compareBy({ it.createdAt }, { it.id }))
        // Nobody waits for what they asked for themselves.
        ready.lastOrNull { it.kind == Kind.ASKED }?.let { return Next(it, now.seconds) }
        val since = lastChoice(suggestions) ?: Long.MAX_VALUE
        // The one with new photos, or the one that has waited the longest.
        val first = ready.firstOrNull { (taken(it) ?: Long.MIN_VALUE) > since } ?: ready.firstOrNull() ?: return null
        return Next(first, opens(suggestions, now))
    }

    /** He starts from the photos taken after this. Null if one of those is waiting already, or he has never shown anything. */
    fun newSince(suggestions: List<Suggestion>, taken: (Suggestion) -> Long?): Long? {
        val since = lastChoice(suggestions) ?: return null
        val hasNew = suggestions.any { it.state == State.WAITING && it.kind != Kind.ASKED && (taken(it) ?: Long.MIN_VALUE) > since }
        return if (hasNew) null else since
    }

    /** The next day, and not right after a late evening. */
    private fun opens(suggestions: List<Suggestion>, now: Moment): Long {
        // A clock that was set back must not keep him waiting.
        val shown = suggestions.filter { it.kind != Kind.ASKED }.mapNotNull { it.shownAt }.filter { it <= now.seconds }.maxOrNull() ?: return now.seconds
        val nextDay = shown - Moment(shown, now.offset).secondOfDay + DAY
        return maxOf(now.seconds, nextDay, shown + Proposals.DARKROOM_HOURS * HOUR)
    }

    /** When he chose the latest of those the user has seen. Not when it was seen, as photos may have been taken in between. */
    private fun lastChoice(suggestions: List<Suggestion>): Long? =
        suggestions.filter { it.kind != Kind.ASKED && it.shownAt != null }.maxOfOrNull { it.createdAt }
}
