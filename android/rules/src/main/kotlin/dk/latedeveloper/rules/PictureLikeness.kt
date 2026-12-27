package dk.latedeveloper.rules

import kotlin.math.abs
import kotlin.math.sqrt

/**
 * Tells whether two photos show the same thing, from a description of each picture as a list of numbers.
 * A platform that can't describe pictures goes without, and then only the time tells two shots of the same thing.
 *
 * [descriptions] are by photo. From [limit] on, two pictures count as different. See [limitOf].
 */
class PictureLikeness(private val descriptions: Map<String, FloatArray>, private val limit: Double) {
    /** From 0 for different things to 1 for the same: 1 up to half the limit. Null if either has no description. */
    internal fun between(a: PhotoFacts, b: PhotoFacts): Double? {
        val distance = distance(descriptions[a.id] ?: return null, descriptions[b.id] ?: return null) ?: return null
        return (2 * (1 - distance / limit)).coerceIn(0.0, 1.0)
    }

    companion object {
        /**
         * What counts as alike is measured in the library itself: closer than 99 of 100 pairs from different days.
         * A few hundred photos from all over the library are enough. Null if there are too few to tell,
         * or nearly all are the same picture.
         */
        fun limitOf(photos: List<Pair<Moment, FloatArray>>): Double? {
            if (photos.size < 20) return null
            val distances = mutableListOf<Double>()
            // Evenly spread pairs, the same ones every time.
            for (step in 7 until photos.size step maxOf(1, photos.size / 60)) {
                for (index in 0 until photos.size - step) {
                    val (taken, description) = photos[index]
                    val (otherTaken, other) = photos[index + step]
                    if (abs(taken.seconds - otherTaken.seconds) > DAY) distance(description, other)?.let { distances += it }
                }
            }
            if (distances.size < 100) return null
            return distances.sorted()[distances.size / 100].takeIf { it > 0 }
        }

        private fun distance(a: FloatArray, b: FloatArray): Double? {
            if (a.size != b.size) return null
            var sum = 0.0
            for (index in a.indices) {
                val apart = a[index].toDouble() - b[index].toDouble()
                sum += apart * apart
            }
            return sqrt(sum)
        }
    }
}
