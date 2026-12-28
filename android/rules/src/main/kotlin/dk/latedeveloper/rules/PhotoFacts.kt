package dk.latedeveloper.rules

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt

/** What the rules know about a photo in the library. Each platform fills this in its own way. */
data class PhotoFacts(
    val id: String,
    val taken: Moment,
    val latitude: Double? = null,
    val longitude: Double? = null,
    /** Where its score sits in this library, from 0 (worst) to 1 (best), less if it is shaken. See [ranks]. */
    val rank: Double = 0.5,
    /** A 64-bit difference hash of a tiny grey copy. Alike photos have nearly the same bits. */
    val look: ULong? = null,
    /** The model that took it, if it is known. */
    val camera: String? = null,
    /** How well each face came out, from 0 to 1. Never whose face it is. */
    val faces: List<Double> = emptyList(),
    val isScreenshot: Boolean = false,
    val isDocument: Boolean = false,
    /** In the buffer, or decided on already. */
    val isUnavailable: Boolean = false,
    val wasInSeries: Boolean = false,
    /** Unavailable, but only because it was shown on its own. A trip or an event may still have it. See [Suggestion.mayJoinSeries]. */
    val mayJoinSeries: Boolean = false,
    /** False until it has been looked at. Then only its time and place count. */
    val isSeen: Boolean = true,
) {
    val isPhotograph: Boolean get() = !isScreenshot && !isDocument
    val hasFaces: Boolean get() = faces.isNotEmpty()
    val hasPlace: Boolean get() = latitude != null && longitude != null

    fun isNearDuplicate(other: PhotoFacts): Boolean {
        if (look == null || other.look == null) return false
        return abs(taken.seconds - other.taken.seconds) <= 120 && (look xor other.look).countOneBits() <= 10
    }

    /** Null if either has no place. */
    fun kilometresTo(other: PhotoFacts): Double? {
        if (latitude == null || longitude == null || other.latitude == null || other.longitude == null) return null
        return kilometres(latitude, longitude, other.latitude, other.longitude)
    }
}

internal fun kilometres(lat1: Double, lon1: Double, lat2: Double, lon2: Double): Double {
    val rad = PI / 180
    val a = sin((lat2 - lat1) * rad / 2)
    val b = sin((lon2 - lon1) * rad / 2)
    val h = a * a + cos(lat1 * rad) * cos(lat2 * rad) * b * b
    return 2 * 6_371 * asin(sqrt(h.coerceAtMost(1.0)))
}

internal val byTime = compareBy<PhotoFacts>({ it.taken.seconds }, { it.id })

/**
 * Scores as ranks from 0 to 1. The platforms score photos differently, so the
 * rules only look at where a photo sits in its own library. Equal scores share a rank.
 */
fun ranks(scores: List<Double>): List<Double> {
    if (scores.size == 1) return listOf(0.5)
    val order = scores.indices.sortedBy { scores[it] }
    val result = DoubleArray(scores.size)
    var start = 0
    while (start < order.size) {
        var end = start
        while (end + 1 < order.size && scores[order[end + 1]] == scores[order[start]]) end++
        for (i in start..end) result[order[i]] = (start + end) / 2.0 / (scores.size - 1)
        start = end + 1
    }
    return result.toList()
}

/** A photo that is probably [shaken] sinks. So of several alike the sharp one wins, and a soft but good one still has a chance. */
fun ranks(scores: List<Double>, shaken: List<Double>): List<Double> = ranks(scores).zip(shaken) { rank, chance -> rank * (1 - chance) }
