package dk.latedeveloper.rules

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

data class Point(val x: Double, val y: Double)

/** From 0 to 1, with the origin at the top left. */
data class Box(val x: Double, val y: Double, val width: Double, val height: Double) {
    val right: Double get() = x + width
    val bottom: Double get() = y + height
    val area: Double get() = width * height

    fun contains(other: Box): Boolean =
        other.x >= x - SLACK && other.y >= y - SLACK && other.right <= right + SLACK && other.bottom <= bottom + SLACK

    fun overlaps(other: Box): Boolean =
        other.x < right - SLACK && other.right > x + SLACK && other.y < bottom - SLACK && other.bottom > y + SLACK

    private companion object {
        const val SLACK = 1e-6
    }
}

/** What each platform found in a photo. */
data class Scene(
    val width: Double,
    val height: Double,
    /** Degrees the horizon leans clockwise, if there is one. */
    val horizon: Double? = null,
    val subject: Box? = null,
    val people: List<Box> = emptyList(),
    val faces: List<Box> = emptyList(),
    /** About how long the subject is in real life, if it is something big. */
    val metres: Double? = null,
)

object Cropper {
    /** Null leaves the photo as it is. The shape is always kept. */
    fun choose(scene: Scene): Crop? {
        val horizon = scene.horizon ?: 0.0
        val lean = if (abs(horizon) in Proposals.STRAIGHTEN_MIN..Proposals.STRAIGHTEN_MAX) (Math.floor(horizon * 100 + 0.5) / 100) else 0.0
        // Levelling that would cost too much, or cut someone, is dropped, and a plain crop tried.
        return (if (lean != 0.0) best(scene, -lean) else null) ?: best(scene, 0.0)
    }

    private fun best(scene: Scene, angle: Double): Crop? {
        val geometry = Geometry(scene.width, scene.height, Crop(0.0, 0.0, 1.0, 1.0, angle), null)
        val everyone = scene.people + scene.faces
        // Someone already cut by the edge may be left out, but not cut further.
        val (whole, cut) = everyone.partition { it.x > EDGE && it.y > EDGE && it.right < 1 - EDGE && it.bottom < 1 - EDGE }
        val keep = whole.map { geometry.turned(it) } + listOfNotNull(scene.subject?.let { geometry.turned(it) })
        val strangers = cut.map { geometry.turned(it) }.filter { box -> scene.subject?.let { geometry.turned(it).overlaps(box) } != true }
        val cutSubjects = cut.map { geometry.turned(it) }.filter { it !in strangers }
        val subject = scene.subject?.let { geometry.turned(it) }

        fun allowed(frame: Box): Boolean =
            keep.all { frame.contains(it) || isWholeFrame(frame) } &&
                (strangers + cutSubjects).all { frame.contains(it) || !frame.overlaps(it) || isWholeFrame(frame) } &&
                (angle == 0.0 || geometry.isInsidePhoto(frame))

        fun score(frame: Box): Double {
            var score = -0.25 * (1 - frame.area)
            if (subject != null) {
                score += 0.8 * min(subject.area / frame.area, 0.12) / 0.12
                score += 0.3 * placement(subject, frame)
            }
            if (strangers.isNotEmpty()) score += 0.3 * strangers.count { !frame.overlaps(it) } / strangers.size
            return score
        }

        val largest = largestScale(scene, angle)
        val smallest = sqrt(Proposals.CROP_MIN_AREA) + 0.0005
        if (largest < smallest) return null
        val start = Box((1 - largest) / 2, (1 - largest) / 2, largest, largest)
        if (!allowed(start)) return null

        var chosen = start
        var chosenScore = score(start) + Proposals.CROP_MIN_GAIN
        for (step in 0..SIZES) {
            val scale = largest + (smallest - largest) * step / SIZES
            for (row in 0..PLACES) for (column in 0..PLACES) {
                val frame = Box((1 - scale) * column / PLACES, (1 - scale) * row / PLACES, scale, scale)
                if (!allowed(frame)) continue
                val score = score(frame)
                if (score > chosenScore + 1e-9) {
                    chosen = frame
                    chosenScore = score
                }
            }
        }
        if (angle == 0.0 && isWholeFrame(chosen)) return null
        return Crop(chosen.x.rounded(), chosen.y.rounded(), chosen.width.rounded(), chosen.height.rounded(), angle)
    }

    private fun isWholeFrame(frame: Box) = frame.width >= 1 - 1e-9

    /** How large a frame of the same shape fits inside the photo once it is turned. */
    private fun largestScale(scene: Scene, angle: Double): Double {
        val a = abs(angle) * PI / 180
        val shape = max(scene.width / scene.height, scene.height / scene.width)
        return 1 / (cos(a) + shape * sin(a))
    }

    /** 1 when the subject's middle is on a third or in the centre, less the further away it is. */
    private fun placement(subject: Box, frame: Box): Double {
        val x = (subject.x + subject.width / 2 - frame.x) / frame.width
        val y = (subject.y + subject.height / 2 - frame.y) / frame.height
        fun off(value: Double) = listOf(1 / 3.0, 0.5, 2 / 3.0).minOf { abs(value - it) }
        return 1 - min(1.0, sqrt(off(x) * off(x) + off(y) * off(y)) / 0.25)
    }

    private const val EDGE = 0.005
    private const val SIZES = 12
    private const val PLACES = 16
}
