package dk.latedeveloper.rules

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.ln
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

    /** Larger by [share] of itself on every side, or smaller. */
    internal fun grown(share: Double) = Box(x - share * width, y - share * height, width * (1 + 2 * share), height * (1 + 2 * share))

    internal fun within(other: Box): Box {
        val left = max(x, other.x)
        val top = max(y, other.y)
        return Box(left, top, min(right, other.right) - left, min(bottom, other.bottom) - top)
    }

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
    /** Degrees the photo leans clockwise by its posts and walls, if that can be told. See [Level]. */
    val upright: Double? = null,
    /** Animals and the like besides the subject. Never cut, but may be left out. With people around, also those in the subject. */
    val things: List<Box> = emptyList(),
    /** Whatever else stands out. A photo may cut it to be turned level, but not just to come closer. */
    val clutter: List<Box> = emptyList(),
    /** About how long the subject is in real life, if it is something big. */
    val metres: Double? = null,
    /** Whether the box around the subject comes from its outline, and so is exact. */
    val isExact: Boolean = false,
)

object Cropper {
    /** Degrees the photo leans clockwise and should be turned back, or 0. */
    fun lean(scene: Scene): Double {
        val horizon = scene.horizon?.takeIf { abs(it) <= Proposals.STRAIGHTEN_MAX }
        val upright = scene.upright
        if (upright != null) {
            if (abs(upright) !in Proposals.UPRIGHT_MIN..Proposals.UPRIGHT_MAX) return 0.0
            if (horizon == null) return hundredths(upright)
            // When the two disagree, one of them is a slope or a leaning wall.
            if (abs(horizon - upright) > Proposals.UPRIGHT_MIN) return 0.0
        }
        return if (horizon != null && abs(horizon) >= Proposals.STRAIGHTEN_MIN) hundredths(horizon) else 0.0
    }

    /**
     * Null leaves the photo as it is. The shape is always kept. [turned] is the subject and the things as they were found
     * in the photo once it was turned level, which gives closer boxes than turning the ones from before.
     */
    fun choose(scene: Scene, turned: Scene? = null): Crop? {
        val lean = lean(scene)
        // Levelling that would cost too much, or cut someone, is dropped, and a plain crop tried.
        return (if (lean != 0.0) best(scene, -lean, turned) else null) ?: best(scene, 0.0, null)
    }

    private fun best(scene: Scene, angle: Double, found: Scene?): Crop? {
        val geometry = Geometry(scene.width, scene.height, Crop(0.0, 0.0, 1.0, 1.0, angle), null)
        val everyone = scene.people + scene.faces + scene.faces.filter { face -> scene.people.none { it.overlaps(face) } }.map(::body)
        // Someone already cut by the edge may be left out, but not cut further.
        val (whole, cut) = everyone.partition { it.x > EDGE && it.y > EDGE && it.right < 1 - EDGE && it.bottom < 1 - EDGE }
        val subject = if (found != null) found.subject else scene.subject?.let { geometry.turned(it) }
        val level = angle == 0.0
        // A box around a box that is turned is larger than what's in it.
        val things = if (level) scene.things else (found?.things ?: scene.things.map { geometry.turned(it) }).map { it.grown(-ROUGH) }
        val clutter = if (level) scene.clutter else scene.clutter.map { geometry.turned(it).grown(-ROUGH) }
        // Some air around everyone, unless that is how the photo was taken.
        // With people around, one box around them all is too large once it is turned, so each of them is kept instead.
        val group = if (level || everyone.isEmpty()) listOfNotNull(subject) else emptyList()
        val keep = (whole.map { geometry.turned(it) } + group).map { if (level) it.grown(AIR).within(WHOLE) else it }
        val strangers = cut.map { geometry.turned(it) }.filter { box -> subject?.overlaps(box) != true }
        val cutSubjects = cut.map { geometry.turned(it) }.filter { it !in strangers }

        fun allowed(frame: Box, keep: List<Box>): Boolean =
            isWholeFrame(frame) || keep.all { frame.contains(it) } &&
                (strangers + cutSubjects + things).all { frame.contains(it) || !frame.overlaps(it) } &&
                (level || geometry.isInsidePhoto(frame))

        fun score(frame: Box): Double {
            var score = -0.25 * (1 - frame.area)
            if (subject != null) {
                score += 0.5 * ln(min(subject.area / frame.area, FILLED) / FILLED)
                score += 0.3 * placement(subject, frame)
            }
            if (strangers.isNotEmpty()) score += 0.3 * strangers.count { !frame.overlaps(it) } / strangers.size
            return score
        }

        val largest = largestScale(scene, angle)
        // A subject that gets lost is worth a closer crop.
        val least = if (subject == null) Proposals.CROP_MIN_AREA else (0.15 + subject.area * 15).coerceIn(Proposals.CROP_MIN_AREA_LOST, Proposals.CROP_MIN_AREA)
        if (largest < sqrt(Proposals.CROP_MIN_AREA) + 0.0005) return null
        val smallest = sqrt(least) + 0.0005
        val start = Box((1 - largest) / 2, (1 - largest) / 2, largest, largest)
        // The box around an animal is often only roughly right, and that shouldn't stop a photo that clearly leans from being
        // levelled. When it is exact, going into it would cut an ear or a tail.
        val slack = if (found?.isExact == true) EXACT else ROUGH
        val isRough = subject != null && everyone.isEmpty() && abs(angle) >= CLEARLY
        if (!allowed(start, if (isRough) listOf(subject.grown(-slack)) else keep)) return null

        // A face or a body may be found without the feet, so coming closer may not take more of the subject than turning does.
        val shown = if (level || everyone.isEmpty()) null else subject?.within(start)

        var chosen = start
        var chosenScore = score(start) + Proposals.CROP_MIN_GAIN
        for (step in 0..SIZES) {
            val scale = largest + (smallest - largest) * step / SIZES
            for (row in 0..PLACES) for (column in 0..PLACES) {
                val frame = Box((1 - scale) * column / PLACES, (1 - scale) * row / PLACES, scale, scale)
                if (!allowed(frame, keep)) continue
                if (step > 0 && shown != null && !frame.contains(shown)) continue
                // Turning the photo level may cost some clutter, but coming closer than that may not.
                if (step > 0 && clutter.any { frame.overlaps(it) && !frame.contains(it) }) continue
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

    /** About where the rest of someone is when only the face was found. */
    private fun body(face: Box) = Box(face.x - face.width, face.y - face.height / 2, 3 * face.width, 8 * face.height).within(WHOLE)

    private fun hundredths(value: Double) = Math.floor(value * 100 + 0.5) / 100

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

    private val WHOLE = Box(0.0, 0.0, 1.0, 1.0)
    private const val EDGE = 0.005
    private const val ROUGH = 0.06      // of the box, on each side
    private const val EXACT = 0.01
    private const val CLEARLY = 5.0     // degrees
    private const val AIR = 0.08        // of the box, on each side
    private const val FILLED = 0.5      // of the frame, when the subject takes up as much as it needs
    private const val SIZES = 12
    private const val PLACES = 16
}
