package dk.latedeveloper.rules

import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

/** From 0 at [none] to 1 at [full], and even in between. */
internal fun ramp(value: Double, none: Double, full: Double): Double = ((value - none) / (full - none)).coerceIn(0.0, 1.0)

/**
 * The extra that suits this photo, or null, which is what most photos get. Each extra has a grade from 0 to 1: all that
 * speaks for it multiplied, so one good reason against it is enough. The best one wins if it beats no extra at all.
 */
fun Touch.Companion.choose(scene: Scene, picture: Picture, depth: Depth?): Touch? {
    val judge = Judge(scene, picture, depth ?: return null)
    val fisheye = judge.fisheye()
    val bokeh = judge.bokeh()
    return when {
        max(fisheye, bokeh) <= NO_EXTRA -> null
        fisheye > bokeh -> Touch(FISHEYE, strength = judge.bend)
        else -> judge.lens()
    }
}

/** What no extra at all is worth. */
private const val NO_EXTRA = 0.5

internal class Judge(private val scene: Scene, picture: Picture, private val depth: Depth) {
    private val small = picture.shrunk(LOOK_AT)
    private val width = small.width
    private val height = small.height
    private val light = DoubleArray(width * height) {
        val pixel = small.argb[it]
        brightness((pixel shr 16 and 255).toDouble(), (pixel shr 8 and 255).toDouble(), (pixel and 255).toDouble())
    }
    /** Null too for something endlessly far away, like a bird in the sky. */
    private val body = scene.subject?.let { Body(depth, it) }?.takeIf { it.near > 0 }

    /** Something clear and close, with an untidy background far behind it. */
    fun bokeh(): Double {
        val body = body ?: return 0.0
        var room = 0.0
        var unrest = 0.0
        for (y in 1 until height - 1) for (x in 1 until width - 1) {
            val i = y * width + x
            val share = behind(depth.at((x + 0.5) / width, (y + 0.5) / height), body.limit)
            room += share
            unrest += share * min(hypot(light[i + 1] - light[i - 1], light[i + width] - light[i - width]), 40.0)
        }
        var lost = 0.0
        var all = 0
        body.forEach { x, y -> lost += min(3 * behind(depth.at(x, y), body.limit), 1.0); all++ }
        return ramp(body.box.area, 0.02, 0.12) *
            ramp(room / (width * height), 0.05, 0.3) *
            // In a crate or a corner nothing is far away, and blur looks wrong.
            ramp(depth.share(0.05) / body.near, 0.13, 0.04) *
            ramp(unrest / max(room, 1.0), 3.0, 12.0) *
            // The subject must not have holes.
            ramp(lost / all, 0.35, 0.1) *
            // A lens can't blur much behind something big. Then it's not worth it.
            ramp(radius, 0.001, 0.004)
    }

    /** The blur a real, fast lens would give. All faces stay sharp. */
    fun lens(): Touch? {
        val body = body ?: return null
        val faces = scene.faces.minOfOrNull { face -> faceDepth(face) + 0.03 }
        val subject = body.box.takeIf { scene.faces.isEmpty() && scene.people.isEmpty() }   // where people are is never stored
        return Touch(
            Touch.BOKEH, strength = radius.rounded(), focus = min(body.focus, faces ?: 1.0).rounded(),
            x = subject?.x?.rounded(), y = subject?.y?.rounded(), width = subject?.width?.rounded(), height = subject?.height?.rounded(),
        )
    }

    /** Something large in the middle that comes towards the camera, like a nose. Never people. */
    fun fisheye(): Double {
        val body = body ?: return 0.0
        if (scene.faces.isNotEmpty() || scene.people.isNotEmpty()) return 0.0
        val box = body.box
        return ramp(hypot(box.x + box.width / 2 - 0.5, box.y + box.height / 2 - 0.5), 0.2, 0.07) *
            ramp(box.area, 0.1, 0.35) *
            // Something flat, seen from the side, gets hard to recognise.
            ramp(nose(), 0.1, 0.22) *
            ramp(bend, 0.15, 0.4)
    }

    /** The strongest bend that keeps the subject in the picture. */
    val bend: Double by lazy {
        val body = body ?: return@lazy 0.0
        val box = body.box
        val aspect = height.toDouble() / width
        val corner = hypot(1.0, aspect) / 2
        /** What the frame cuts already is not lost by the bend. */
        fun counts(x: Double, y: Double) =
            if (abs(x) > abs(y)) (if (x < 0) box.x > 0.02 else box.right < 0.98) else (if (y < 0) box.y > 0.02 else box.bottom < 0.98)
        // For each place, how far the frame is in that direction, and how far from the middle that is.
        val reaches = mutableListOf<Pair<Double, Double>>()
        var all = 0
        for (row in 0 until 60) for (column in 0 until 60) {
            val x = box.x + box.width * (column + 0.5) / 60
            val y = box.y + box.height * (row + 0.5) / 60
            if (depth.at(x, y) < body.limit - 0.03) continue
            all++
            if (!counts(x - 0.5, y - 0.5)) continue
            val reach = 0.5 / max(max(abs(x - 0.5), abs(y - 0.5)), 1e-9)
            reaches += reach to hypot((x - 0.5) * reach, (y - 0.5) * reach * aspect) / corner
        }
        (50 downTo 1).map { it / 100.0 }.firstOrNull { strength ->
            reaches.count { (reach, edge) -> reach * (1 - strength * (1 - edge * edge)) < 1 } <= 0.02 * all
        } ?: 0.0
    }

    /** How much nearer the middle of the subject is than its rim. */
    private fun nose(): Double {
        val body = body ?: return 0.0
        var middle = 0.0
        var middles = 0
        var rim = 0.0
        var rims = 0
        body.forEach { x, y ->
            val away = hypot((x - body.box.x) / body.box.width * 2 - 1, (y - body.box.y) / body.box.height * 2 - 1)
            if (away < 0.5) { middle += depth.at(x, y); middles++ } else if (away > 0.75) { rim += depth.at(x, y); rims++ }
        }
        return if (middles == 0 || rims == 0) 0.0 else (middle / middles - rim / rims) / body.near
    }

    /** How blurred what is endlessly far away gets: the radius, as a share of the photo's longer side. */
    private val radius: Double by lazy {
        val box = scene.subject ?: return@lazy 0.0
        val longer = max(scene.width, scene.height)
        val face = scene.faces.maxOfOrNull { it.height * scene.height / longer }
        // How much of the longer side one metre at the subject covers.
        val metre = if (face != null) face / FACE else max(box.width * scene.width, box.height * scene.height) / longer / (scene.metres ?: SMALL)
        min(LENS * metre / 2, MOST)
    }

    /** The farther part of the middle of a face. */
    private fun faceDepth(face: Box): Double = (0 until 25).map { i ->
        depth.at(face.x + face.width * (0.3 + 0.1 * (i % 5)), face.y + face.height * (0.3 + 0.1 * (i / 5)))
    }.sorted()[2]

    private companion object {
        const val LOOK_AT = 640
        /** In metres: how wide the opening of the lens is, as in a 50 mm lens at f/1.1 or an 85 mm at f/1.9. */
        const val LENS = 0.045
        const val FACE = 0.24
        /** A subject of unknown size, such as a pet. */
        const val SMALL = 0.4
        const val MOST = 0.021
    }
}

/** A copy with the longer side at most [longest]. Each pixel is the average of those that fall in it. */
internal fun Picture.shrunk(longest: Int): Picture {
    if (max(width, height) <= longest) return this
    val shrink = longest.toDouble() / max(width, height)
    val newWidth = (width * shrink + 0.5).toInt().coerceAtLeast(1)
    val newHeight = (height * shrink + 0.5).toInt().coerceAtLeast(1)
    val sums = LongArray(newWidth * newHeight * 3)
    val counts = IntArray(newWidth * newHeight)
    for (y in 0 until height) {
        val row = (y.toLong() * newHeight / height).toInt() * newWidth
        for (x in 0 until width) {
            val pixel = argb[y * width + x]
            val i = row + (x.toLong() * newWidth / width).toInt()
            sums[i * 3] += (pixel shr 16 and 255).toLong()
            sums[i * 3 + 1] += (pixel shr 8 and 255).toLong()
            sums[i * 3 + 2] += (pixel and 255).toLong()
            counts[i]++
        }
    }
    return Picture(newWidth, newHeight, IntArray(counts.size) { i ->
        val n = counts[i]
        pack((sums[i * 3] / n).toInt(), (sums[i * 3 + 1] / n).toInt(), (sums[i * 3 + 2] / n).toInt())
    })
}
