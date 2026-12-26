package dk.latedeveloper.rules

import kotlin.math.abs

/** Photos that belong together, in the order they were taken. */
data class FoundSeries(val kind: Kind, val photos: List<PhotoFacts>)

object SeriesFinder {
    /** Trips first, then events, then earlier years, each by time. */
    fun find(photos: List<PhotoFacts>, now: Moment): List<FoundSeries> {
        val sorted = photos.filter { it.isPhotograph }.sortedWith(byTime)
        val trips = trips(sorted)
        val onTrips = trips.flatten().mapTo(HashSet()) { it.id }
        val rested = { group: List<PhotoFacts> -> now.seconds - group.last().taken.seconds >= Proposals.REST_DAYS * DAY }

        return trips.filter(rested).mapNotNull { offer(Kind.TRIP, it) } +
            events(sorted.filter { it.id !in onTrips }).filter(rested).mapNotNull { offer(Kind.EVENT, it) } +
            sorted.groupBy { anniversary(it.taken, now) }.filterKeys { it != null }.values.mapNotNull { offer(Kind.EARLIER_YEAR, it) }
    }

    /**
     * 3 to 7 of the photos, or null if fewer than three are good enough.
     * Near-duplicates are reduced to the best one, and the choice is spread over the whole time.
     */
    fun choose(photos: List<PhotoFacts>): List<PhotoFacts>? {
        val best = mutableListOf<PhotoFacts>()
        photos.filter { it.rank >= Proposals.SERIES_GOOD_ENOUGH }
            .sortedWith(compareByDescending<PhotoFacts> { it.rank }.then(byTime))
            .forEach { photo -> if (best.none { it.isNearDuplicate(photo) }) best += photo }
        if (best.size < Proposals.SERIES_MIN) return null

        val count = (Proposals.SERIES_MIN + (best.size - Proposals.SERIES_MIN) / 4).coerceAtMost(Proposals.SERIES_MAX)
        val even = (best.maxOf { it.taken.seconds } - best.minOf { it.taken.seconds }).toDouble() / (count - 1)
        val chosen = mutableListOf(best.removeAt(0))
        while (chosen.size < count) {
            // A good photo counts for more the further it is from the ones already chosen.
            val next = best.maxBy { photo ->
                val distance = chosen.minOf { abs(it.taken.seconds - photo.taken.seconds) }
                photo.rank + if (even > 0) 0.5 * (distance / even).coerceAtMost(1.0) else 0.0
            }
            best -= next
            chosen += next
        }
        return chosen.sortedWith(byTime)
    }

    /** A group is offered once. What the user left out then isn't offered as a new series. */
    private fun offer(kind: Kind, group: List<PhotoFacts>): FoundSeries? {
        if (group.any { it.wasInSeries }) return null
        val free = group.filter { !it.isUnavailable }
        return if (free.size >= Proposals.SERIES_MIN) FoundSeries(kind, free) else null
    }

    private fun trips(sorted: List<PhotoFacts>): List<List<PhotoFacts>> {
        val placed = sorted.filter { it.hasPlace }
        val home = home(placed) ?: return emptyList()
        val groups = mutableListOf<MutableList<PhotoFacts>>()
        var previous: PhotoFacts? = null
        for (photo in placed) {
            val away = kilometres(photo.latitude!!, photo.longitude!!, home.first, home.second) > Proposals.AWAY_KILOMETRES
            if (away) {
                val last = previous
                val continues = last != null && photo.taken.seconds - last.taken.seconds <= Proposals.TRIP_GAP_HOURS * HOUR
                if (continues) groups.last() += photo else groups += mutableListOf(photo)
            }
            previous = photo.takeIf { away }
        }
        return groups.filter { it.last().taken.seconds - it.first().taken.seconds <= Proposals.TRIP_MAX_DAYS * DAY }
    }

    /** The middle of the tenth-of-a-degree square with photos from most different days. */
    private fun home(placed: List<PhotoFacts>): Pair<Double, Double>? {
        val square = placed.groupBy { Math.floor(it.latitude!! * 10) to Math.floor(it.longitude!! * 10) }.values
            .maxWithOrNull(compareBy<List<PhotoFacts>> { group -> group.distinctBy { it.taken.day }.size }.thenBy { it.size }.thenByDescending { it.first().taken.seconds })
            ?: return null
        return square.sumOf { it.latitude!! } / square.size to square.sumOf { it.longitude!! } / square.size
    }

    private fun events(sorted: List<PhotoFacts>): List<List<PhotoFacts>> {
        val groups = mutableListOf<MutableList<PhotoFacts>>()
        for (photo in sorted) {
            val group = groups.lastOrNull()
            val placed = group?.firstOrNull { it.hasPlace }
            val continues = group != null &&
                photo.taken.seconds - group.last().taken.seconds <= Proposals.EVENT_GAP_HOURS * HOUR &&
                photo.taken.seconds - group.first().taken.seconds <= Proposals.EVENT_MAX_HOURS * HOUR &&
                (placed?.kilometresTo(photo) ?: 0.0) <= Proposals.EVENT_KILOMETRES
            if (continues) group!! += photo else groups += mutableListOf(photo)
        }
        return groups.filter { it.size >= Proposals.EVENT_MIN_PHOTOS }
    }
}
