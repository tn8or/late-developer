package dk.latedeveloper.rules

import kotlin.math.ceil

enum class Reason(val key: String, internal val share: Double) {
    BEST("best", 0.6),
    EARLIER_YEAR("earlierYear", 0.25),
    WILD_CARD("wildCard", 0.15),
}

data class Pick(val photo: String, val reason: Reason)

/**
 * What to develop next: one photo, or a series in the order it was taken.
 * [from] is the whole series. A platform that can look closer at it may choose again, with [SeriesFinder.choose].
 */
data class Plan(val kind: Kind, val photos: List<String>, val from: List<PhotoFacts> = emptyList())

object Picker {
    /** Null if nothing is left. [since] is from [DarkroomTime.newSince]: a photo taken after it comes first. */
    fun next(photos: List<PhotoFacts>, now: Moment, taste: Taste, random: SeededRandom, since: Long? = null): Plan? {
        since?.let { new(photos, it, now) }?.let { return Plan(Kind.SINGLE, listOf(it.photo)) }
        if (random.nextDouble() < seriesShare(taste)) series(photos, now, random)?.let { return it }
        return single(photos, now, taste, random)?.let { Plan(Kind.SINGLE, listOf(it.photo)) }
    }

    /** The best photo taken since then, or null if there is none worth showing. */
    fun new(photos: List<PhotoFacts>, since: Long, now: Moment): Pick? = photos
        .filter { it.isPhotograph && !it.isUnavailable && it.isSeen && it.rank >= FAIR && it.taken.seconds > since && it.taken.seconds <= now.seconds }
        .minWithOrNull(byRank)?.let { Pick(it.id, Reason.BEST) }

    private const val FAIR = 0.3
    private val byRank = compareByDescending<PhotoFacts> { it.rank }.then(byTime)

    /** One of the three best series. A trip counts for a little more than the rest. */
    private fun series(photos: List<PhotoFacts>, now: Moment, random: SeededRandom): Plan? {
        val best = SeriesFinder.find(photos, now)
            .mapNotNull { found -> SeriesFinder.choose(found.photos)?.let { found to it } }
            .sortedByDescending { (found, chosen) -> chosen.sumOf { it.rank } / chosen.size + if (found.kind == Kind.TRIP) 0.2 else 0.0 }
            .take(3)
        if (best.isEmpty()) return null
        val (found, chosen) = best[random.nextIndex(best.size)]
        return Plan(found.kind, chosen.map { it.id }, found.photos)
    }

    /** How often the next suggestion should be a series: even to begin with, then towards what is kept. */
    fun seriesShare(taste: Taste): Double {
        val series = taste.share("kind.series", 0.5)
        return series / (series + taste.share("kind.single", 0.5))
    }

    /** Picks one photo, or null if nothing is left. */
    fun single(photos: List<PhotoFacts>, now: Moment, taste: Taste, random: SeededRandom): Pick? {
        val candidates = photos.filter { it.isPhotograph && !it.isUnavailable && it.isSeen }.sortedWith(byRank)
        if (candidates.isEmpty()) return null
        val fair = candidates.filter { it.rank >= FAIR }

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
