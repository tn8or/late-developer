package dk.latedeveloper.rules

import kotlin.math.ceil

enum class Reason(val key: String, internal val share: Double) {
    BEST("best", 0.6),
    EARLIER_YEAR("earlierYear", 0.25),
    WILD_CARD("wildCard", 0.15),
}

data class Pick(val photo: String, val reason: Reason)

object Picker {
    /** How often the next suggestion should be a series: even to begin with, then towards what is kept. */
    fun seriesShare(taste: Taste): Double {
        val series = taste.share("kind.series", 0.5)
        return series / (series + taste.share("kind.single", 0.5))
    }

    /** Picks one photo, or null if nothing is left. */
    fun single(photos: List<PhotoFacts>, now: Moment, taste: Taste, random: SeededRandom): Pick? {
        val candidates = photos.filter { it.isPhotograph && !it.isUnavailable }.sortedWith(compareByDescending<PhotoFacts> { it.rank }.then(byTime))
        if (candidates.isEmpty()) return null
        val fair = candidates.filter { it.rank >= 0.3 }

        val shares = Reason.entries.map { taste.share("reason.${it.key}", it.share) }
        var left = random.nextDouble() * shares.sum()
        val wanted = Reason.entries.firstOrNull { left -= shares[it.ordinal]; left < 0 } ?: Reason.BEST

        val pool = when (wanted) {
            Reason.BEST -> emptyList()
            Reason.EARLIER_YEAR -> top(fair.filter { isSameWeekEarlier(it.taken, now) })
            Reason.WILD_CARD -> fair.filter { now.seconds - it.taken.seconds > 365 * DAY }
        }
        // Nothing fits the reason: take one of the best instead, and say so.
        return if (pool.isEmpty()) Pick(top(candidates).pick(random), Reason.BEST) else Pick(pool.pick(random), wanted)
    }

    /** The best tenth, at least one. */
    private fun top(sorted: List<PhotoFacts>) = sorted.take(ceil(sorted.size / 10.0).toInt())

    private fun List<PhotoFacts>.pick(random: SeededRandom) = this[random.nextIndex(size)].id
}
