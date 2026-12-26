package dk.latedeveloper.rules

import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.sin

/** Where each point of the result comes from in an original of [width] by [height]. */
class Geometry(private val width: Double, private val height: Double, private val crop: Crop?, private val touch: Touch?) {
    private val angle = (crop?.angle ?: 0.0) * PI / 180

    fun source(point: Point): Point {
        val bent = if (touch?.kind == Touch.FISHEYE) fisheye(point, touch.strength) else point
        if (crop == null) return bent
        return turn(Point(crop.x + bent.x * crop.width, crop.y + bent.y * crop.height), -angle)
    }

    /** Extra light at a point in the original: most in the middle, none from [Touch.radius] and out. */
    fun extraStops(point: Point): Double {
        if (touch?.kind != Touch.LIGHT || touch.x == null || touch.y == null || touch.radius == null) return 0.0
        val distance = hypot((point.x - touch.x) * width, (point.y - touch.y) * height) / (touch.radius * max(width, height))
        if (distance >= 1) return 0.0
        val fade = 1 - distance * distance
        return touch.strength * fade * fade
    }

    /** The box around [box] once the photo is turned. */
    internal fun turned(box: Box): Box {
        if (angle == 0.0) return box
        val corners = corners(box).map { turn(it, angle) }
        val left = corners.minOf { it.x }
        val top = corners.minOf { it.y }
        return Box(left, top, corners.maxOf { it.x } - left, corners.maxOf { it.y } - top)
    }

    internal fun isInsidePhoto(frame: Box): Boolean =
        corners(frame).map { turn(it, -angle) }.all { it.x in -1e-6..1 + 1e-6 && it.y in -1e-6..1 + 1e-6 }

    private fun corners(box: Box) =
        listOf(Point(box.x, box.y), Point(box.right, box.y), Point(box.x, box.bottom), Point(box.right, box.bottom))

    /** Clockwise about the middle of the photo. */
    private fun turn(point: Point, angle: Double): Point {
        val x = (point.x - 0.5) * width
        val y = (point.y - 0.5) * height
        return Point((x * cos(angle) - y * sin(angle)) / width + 0.5, (x * sin(angle) + y * cos(angle)) / height + 0.5)
    }

    /** Enlarges the middle and leaves the corners where they are. */
    private fun fisheye(point: Point, strength: Double): Point {
        val w = width * (crop?.width ?: 1.0)
        val h = height * (crop?.height ?: 1.0)
        val x = point.x - 0.5
        val y = point.y - 0.5
        val r = hypot(x * w, y * h) / (hypot(w, h) / 2)
        val scale = 1 - strength * (1 - r * r)
        return Point(0.5 + x * scale, 0.5 + y * scale)
    }
}
