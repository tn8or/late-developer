package dk.latedeveloper.rules

import kotlin.math.abs
import kotlin.math.ln

/** Which photos of a series stay. Every photo has to get over a bar that rises with what is already chosen, so there is no fixed number. */
internal class SeriesChooser(photos: List<PhotoFacts>, private val likeness: PictureLikeness?) {
    private val photos = photos.sortedWith(byTime)

    /** Seconds from the first photo, but a night or a quiet day counts as [LONG_PAUSE] only. */
    private val times = this.photos.zipWithNext { a, b -> (b.taken.seconds - a.taken.seconds).coerceAtMost(LONG_PAUSE) }
        .runningFold(0L) { time, pause -> time + pause }
    private val part = (times.last() / PARTS).coerceAtLeast(Proposals.MOMENT_MINUTES * 60.0)
    private val worths = worths()

    fun choose(): List<PhotoFacts> {
        if (photos.isEmpty()) return emptyList()
        val chosen = withEveryDay(best())
        val result = mutableListOf<PhotoFacts>()
        for (index in chosen.sorted()) {
            val others = chosen.mapTo(HashSet()) { photos[it].id } + result.map { it.id }
            result += bestFaces(photos[index], others)
        }
        return result.sortedWith(byTime)
    }

    /** The best one first, and then always the one that adds most. */
    private fun best(): List<Int> {
        val people = share(photos.indices.toList())
        val left = photos.indices.toMutableList()
        val chosen = mutableListOf<Int>()
        // How much each photo is like the chosen one it is most like, and how far it is from the nearest.
        val seen = DoubleArray(photos.size)
        val far = DoubleArray(photos.size) { Double.POSITIVE_INFINITY }
        while (left.isNotEmpty()) {
            val needsPeople = chosen.isNotEmpty() && share(chosen) < people
            val bar = RISE * ln(1.0 + chosen.size) + STEEP_RISE * (chosen.size - PLENTY).coerceAtLeast(0)
            val values = left.map { index ->
                if (chosen.isEmpty()) return@map worths[index]
                worths[index] - seen[index] + NEW_PART * (far[index] / part).coerceAtMost(1.0) +
                    (if (needsPeople && photos[index].hasFaces) MORE_PEOPLE else 0.0) - bar
            }
            val most = values.max()
            val at = values.indexOf(most)
            // A small series still gets its few photos, if they are fair.
            if (most < Proposals.SERIES_BAR && (chosen.size >= Proposals.SERIES_MIN || photos[left[at]].rank < Proposals.SERIES_FAIR)) break
            val new = left.removeAt(at)
            chosen += new
            left.removeAll { isSameShot(photos[new], photos[it]) }
            for (index in left) {
                seen[index] = maxOf(seen[index], sameness(photos[new], photos[index]))
                far[index] = minOf(far[index], abs(times[new] - times[index]).toDouble())
            }
        }
        return chosen
    }

    private fun share(indices: List<Int>) = indices.count { photos[it].hasFaces }.toDouble() / indices.size

    /** Every day gets its best photo, if it is fair, also when the other days are far better. */
    private fun withEveryDay(best: List<Int>): List<Int> {
        val chosen = best.toMutableList()
        for (day in photos.indices.groupBy { photos[it].taken.day }.toSortedMap().values) {
            if (chosen.any { it in day }) continue
            day.filter { index -> photos[index].rank >= Proposals.SERIES_FAIR && chosen.none { isSameShot(photos[it], photos[index]) } }
                .maxByOrNull { worths[it] }?.let { chosen += it }
        }
        return chosen
    }

    /** Of the same people posed again, the one where the faces came out clearly best. */
    private fun bestFaces(photo: PhotoFacts, others: Set<String>): PhotoFacts {
        if (!photo.hasFaces || likeness == null) return photo
        val quality = { it: PhotoFacts -> it.faces.sum() / it.faces.size }
        val best = photos.filter {
            abs(it.taken.seconds - photo.taken.seconds) <= SAME_SHOT_SECONDS && it.faces.size == photo.faces.size &&
                it.rank >= photo.rank - 0.2 && it.id !in others && (likeness.between(it, photo) ?: 0.0) >= NEARLY_SAME
        }.maxByOrNull(quality)
        return if (best != null && quality(best) > quality(photo) + 0.05) best else photo
    }

    /**
     * How good a photo is in the whole library, in its series and among those taken within an hour, in equal parts.
     * Without the last one, a bright morning would leave nothing for a dark evening.
     */
    private fun worths(): List<Double> {
        val own = ranks(photos.map { it.rank })
        var from = 0
        var to = 0
        return photos.mapIndexed { index, photo ->
            while (photo.taken.seconds - photos[from].taken.seconds > HOUR) from++
            while (to < photos.size && photos[to].taken.seconds - photo.taken.seconds <= HOUR) to++
            val others = (to - from - 1).toDouble()
            // Best of two or three says little, so then the series counts instead.
            val trust = (others / 5).coerceAtMost(1.0)
            val local = if (others > 0) photos.subList(from, to).count { it.rank < photo.rank } / others else 0.0
            (photo.rank + own[index] + trust * local + (1 - trust) * own[index]) / 3
        }
    }

    /** Posed again, one of a burst, an edited copy, or the same thing from the same angle at another time. */
    private fun isSameShot(a: PhotoFacts, b: PhotoFacts): Boolean {
        val apart = abs(a.taken.seconds - b.taken.seconds)
        val alike = likeness?.between(a, b) ?: return apart <= SAME_SHOT_SECONDS || a.isNearDuplicate(b)
        return alike == 1.0 || apart <= NEAR_SECONDS && alike >= NEARLY_SAME
    }

    private fun sameness(a: PhotoFacts, b: PhotoFacts): Double {
        val apart = abs(a.taken.seconds - b.taken.seconds) / (Proposals.MOMENT_MINUTES * 60.0)
        return maxOf(SAME_MOMENT * (1 - apart).coerceAtLeast(0.0), SAME_THING * (likeness?.between(a, b) ?: 0.0))
    }

    private companion object {
        /** How much the bar rises as the choice grows. */
        const val RISE = 0.08
        /** From this many on it rises faster, so a trip with a thousand photos is still something to look through. */
        const val PLENTY = 30
        const val STEEP_RISE = 0.01
        /** What a photo loses if it was taken at the same time as one already chosen, or shows the same thing. */
        const val SAME_MOMENT = 0.35
        const val SAME_THING = 0.35
        /** What it gains in a part of the series, one of six, that has nothing yet, and by showing people when the choice has too few. */
        const val NEW_PART = 0.25
        const val PARTS = 6.0
        const val MORE_PEOPLE = 0.15
        /** Posed again, or one of a burst: within this time and nearly the same picture. */
        const val NEAR_SECONDS = 60L
        const val NEARLY_SAME = 0.7
        /** The same without anything to tell how alike the pictures are. */
        const val SAME_SHOT_SECONDS = 15L
        const val LONG_PAUSE = 2 * HOUR
    }
}
