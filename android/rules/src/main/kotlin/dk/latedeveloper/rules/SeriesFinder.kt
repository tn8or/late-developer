package dk.latedeveloper.rules

import kotlin.math.abs
import kotlin.math.floor

/** Photos that belong together, in the order they were taken. */
data class FoundSeries(val kind: Kind, val photos: List<PhotoFacts>)

object SeriesFinder {
    /** Trips first, then events, then earlier years, each by time. */
    fun find(photos: List<PhotoFacts>, now: Moment): List<FoundSeries> {
        val library = photos.filter { it.isPhotograph }.sortedWith(byTime)
        val placed = withPlaces(library)
        val trips = Trips(library).find(placed)
        val onTrips = trips.flatten().mapTo(HashSet()) { it.id }
        val events = Events(placed.filter { it.id !in onTrips }).find()
        val rested = { group: List<PhotoFacts> -> now.seconds - group.last().taken.seconds >= Proposals.REST_DAYS * DAY }

        // A trip or an event is told as a whole first, not a week of it because of the date.
        val waiting = (trips + events).filter { group -> group.none { it.wasInSeries } }.flatten().mapTo(HashSet()) { it.id }
        val years = placed.filter { it.id !in waiting }.groupBy { anniversary(it.taken, now) }.filterKeys { it != null }
        return trips.filter(rested).mapNotNull { offer(Kind.TRIP, it) } +
            events.filter(rested).mapNotNull { offer(Kind.EVENT, it) } +
            years.values.mapNotNull { offer(Kind.EARLIER_YEAR, it) }
    }

    /**
     * The photos of a series that are worth keeping, in the order they were taken, or null if fewer than three are fair.
     * On its own scale even the worst trip has a best photo, so this looks at the whole library's.
     * Also null if the user has seen every one of them on its own already.
     */
    fun choose(photos: List<PhotoFacts>, likeness: PictureLikeness? = null): List<PhotoFacts>? =
        SeriesChooser(photos, likeness).choose().takeIf { chosen -> !chosen.all { it.isUnavailable } && chosen.count { it.rank >= Proposals.SERIES_FAIR } >= Proposals.SERIES_MIN }

    /**
     * A group is offered once. What the user left out then isn't offered as a new series.
     * It waits until nearly all of it has been looked at, as half a trip gives a poor choice.
     */
    private fun offer(kind: Kind, group: List<PhotoFacts>): FoundSeries? {
        if (group.any { it.wasInSeries }) return null
        if (group.count { it.isSeen } * 10 < group.size * 9) return null
        val free = group.filter { !it.isUnavailable && it.isSeen }
        if (free.size < Proposals.SERIES_MIN) return null
        // Those shown on their own only come along. They don't make a series by themselves.
        return FoundSeries(kind, if (kind == Kind.EARLIER_YEAR) free else group.filter { (!it.isUnavailable || it.mayJoinSeries) && it.isSeen })
    }

    /**
     * Big cameras rarely know where they are. A photo without a place gets the one of the photo nearest in time, within a day.
     * A phone that usually knows only borrows from itself, as two people's phones can be in different places.
     */
    private fun withPlaces(library: List<PhotoFacts>): List<PhotoFacts> {
        val byCamera = library.filter { it.hasPlace && it.camera != null }.groupBy { it.camera }
        // Phones first, so a big camera can borrow from a phone photo that got its place that way.
        val phones = library.map { photo -> byCamera[photo.camera]?.let { borrow(photo, it) } ?: photo }
        val known = phones.filter { it.hasPlace }
        return phones.map { if (it.camera in byCamera) it else borrow(it, known) }
    }

    private fun borrow(photo: PhotoFacts, known: List<PhotoFacts>): PhotoFacts {
        if (photo.hasPlace) return photo
        val apart = { other: PhotoFacts -> abs(other.taken.seconds - photo.taken.seconds) }
        val after = known.firstIndexFrom(photo.taken.seconds)
        val nearest = known.subList((after - 1).coerceAtLeast(0), (after + 1).coerceAtMost(known.size)).minByOrNull(apart)
        if (nearest == null || apart(nearest) > DAY) return photo
        return photo.copy(latitude = nearest.latitude, longitude = nearest.longitude)
    }
}

private const val HALF_YEAR = 182 * DAY

/** Where the photos taken at this time or later begin. The photos must be in the order they were taken. */
private fun List<PhotoFacts>.firstIndexFrom(time: Long): Int {
    var low = 0
    var high = size
    while (low < high) {
        val middle = (low + high) / 2
        if (this[middle].taken.seconds < time) low = middle + 1 else high = middle
    }
    return low
}

/** From half a year before to half a year after. */
private fun List<PhotoFacts>.around(time: Long): IntRange = firstIndexFrom(time - HALF_YEAR) until firstIndexFrom(time + HALF_YEAR + 1)

/**
 * Photos far from every place someone usually is around that time.
 * The usual places are worked out when they are needed, and are never stored, sent or shown.
 */
private class Trips(private val library: List<PhotoFacts>) {
    private class Visited(val latitude: Double, val longitude: Double, val months: Int, val days: Int, val first: PhotoFacts)

    private val always by lazy { visited(library) }

    fun find(placed: List<PhotoFacts>): List<List<PhotoFacts>> {
        val usual = HashMap<Long, List<Visited>>()
        val trips = mutableListOf<MutableList<PhotoFacts>>()
        var isOpen = false
        for (photo in placed) {
            if (!photo.hasPlace) continue
            val places = usual.getOrPut(photo.taken.day / 14) { usualPlaces(photo.taken.seconds) }
            if (places.any { kilometres(photo.latitude!!, photo.longitude!!, it.latitude, it.longitude) <= Proposals.AWAY_KILOMETRES }) {
                isOpen = false
            } else if (isOpen && goesOn(trips.last().last(), photo)) {
                trips.last() += photo
            } else {
                trips += mutableListOf(photo)
                isOpen = true
            }
        }
        return trips.filter { it.size >= Proposals.SERIES_MIN }
    }

    private fun goesOn(last: PhotoFacts, photo: PhotoFacts): Boolean {
        val gap = photo.taken.seconds - last.taken.seconds
        if (gap <= Proposals.TRIP_GAP_HOURS * HOUR) return true
        return gap <= Proposals.TRIP_QUIET_DAYS * DAY && last.kilometresTo(photo)!! <= Proposals.TRIP_QUIET_KILOMETRES
    }

    /**
     * Places with photos from at least a third as many different months as the place with most, half a year to each side,
     * and a tenth as many days. Without the days, a few short visits would hide real trips nearby.
     */
    private fun usualPlaces(time: Long): List<Visited> {
        val near = visited(library.slice(library.around(time)))
        // Too little to go by around that time, so the whole library decides.
        val known = if (near.isNotEmpty() && near[0].months >= 3) near else always
        val top = known.firstOrNull() ?: return emptyList()
        return listOf(top) + known.drop(1).filter { it.months >= 3 && it.months * 3 >= top.months && it.days * 10 >= top.days }
    }

    /** The middles of tenth-of-a-degree squares, the one with photos from most different months first. */
    private fun visited(photos: List<PhotoFacts>): List<Visited> =
        photos.filter { it.hasPlace }.groupBy { floor(it.latitude!! * 10) to floor(it.longitude!! * 10) }.values.map { square ->
            val days = square.mapTo(HashSet()) { it.taken.day }
            val months = days.mapTo(HashSet()) { day -> dateOf(day).let { it.year * 12 + it.month } }
            Visited(square.sumOf { it.latitude!! } / square.size, square.sumOf { it.longitude!! } / square.size, months.size, days.size, square[0])
        }.sortedWith(compareByDescending<Visited> { it.months }.thenByDescending { it.days }.thenBy(byTime) { it.first })
}

/** Stretches with clearly more happening than usual. Forty shots of one cat are one moment. */
private class Events(photos: List<PhotoFacts>) {
    /** Photos taken close together in time and place. */
    private val groups: List<List<PhotoFacts>> = buildList<MutableList<PhotoFacts>> {
        for (photo in photos) {
            val group = lastOrNull()
            val goesOn = group != null && photo.taken.seconds - group.last().taken.seconds <= Proposals.EVENT_GAP_HOURS * HOUR && isNear(photo, group)
            if (goesOn) group += photo else add(mutableListOf(photo))
        }
    }
    private val starts = groups.map { it.first() }
    private val moments = groups.map { moments(it) }
    private val usual = HashMap<Int, Int>()

    fun find(): List<List<PhotoFacts>> {
        val events = mutableListOf<List<PhotoFacts>>()
        val taken = HashSet<Int>()
        for (index in groups.indices) {
            if (index in taken || groups[index].size < Proposals.EVENT_MIN_PHOTOS) continue
            if (!isBusy(index, Proposals.EVENT_MIN_MOMENTS, Proposals.EVENT_TIMES_USUAL)) continue
            // Busy hours up to a day before and after in the same place are the same event, also with a quiet moment in between.
            val joins = { other: Int ->
                other !in taken && isBusy(other, AROUND_MIN_MOMENTS, AROUND_TIMES_USUAL) && isNear(starts[other], groups[index])
            }
            var first = index
            var other = index - 1
            while (other >= 0 && starts[first].taken.seconds - groups[other].last().taken.seconds <= DAY) {
                if (joins(other)) first = other
                other--
            }
            var last = index
            other = index + 1
            while (other < groups.size && starts[other].taken.seconds - groups[last].last().taken.seconds <= DAY) {
                if (joins(other)) last = other
                other++
            }
            val together = (first..last).filter { it !in taken && isNear(starts[it], groups[index]) }
            taken += together
            events += together.flatMap { groups[it] }
        }
        return events
    }

    private fun isBusy(index: Int, atLeast: Int, times: Double) = moments[index] >= atLeast && moments[index] >= times * usual(index)

    /** How many moments a stretch usually has around then. */
    private fun usual(index: Int): Int = usual.getOrPut(index) {
        val near = moments.slice(starts.around(starts[index].taken.seconds)).sorted()
        near[near.size / 2]
    }

    private fun moments(group: List<PhotoFacts>): Int {
        var count = 1
        var began = group[0].taken.seconds
        for (photo in group) {
            if (photo.taken.seconds - began <= Proposals.MOMENT_MINUTES * 60) continue
            count++
            began = photo.taken.seconds
        }
        return count
    }

    /** Also true when either place is unknown. */
    private fun isNear(photo: PhotoFacts, group: List<PhotoFacts>): Boolean =
        (group.firstOrNull { it.hasPlace }?.kilometresTo(photo) ?: 0.0) <= Proposals.EVENT_KILOMETRES

    private companion object {
        /** For the hours before and after, such as the preparations the day before. */
        const val AROUND_MIN_MOMENTS = 3
        const val AROUND_TIMES_USUAL = 2.0
    }
}
