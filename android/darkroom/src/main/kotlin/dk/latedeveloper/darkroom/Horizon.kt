package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.Picture
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.tan

/**
 * Finds a horizon: a straight line across the whole photo with a calm, brighter sky above it.
 * Strict on purpose. A slope or a table that is "levelled" looks worse than a sea that isn't.
 * That is also why `Scene.heads` isn't needed here: a table or a painting is never taken for a horizon.
 */
object Horizon {
    private const val WIDTH = 240
    private const val STEEPEST = 9.0
    private const val CLEAR = 12        // of 255, the least step from sky to land
    private const val COVERED = 0.85    // of the width
    private const val CALM = 5.0        // of 255, the most change from pixel to pixel in the sky

    /** Degrees it leans clockwise, or null. */
    fun of(photo: Picture): Double? {
        val picture = if (photo.width > WIDTH) photo.resized(WIDTH, (photo.height * WIDTH / photo.width).coerceAtLeast(1)) else photo
        val width = picture.width
        val height = picture.height
        if (width < 40 || height < 40) return null
        val grey = IntArray(width * height) { brightness(picture.argb[it]) }

        val rough = sequence {
            for (turn in -20..20) for (middle in height / 5..height * 4 / 5) yield(measure(grey, width, height, turn * 0.5, middle.toDouble()))
        }.filterNotNull().maxByOrNull { it.step } ?: return null
        val line = sequence {
            for (turn in -6..6) for (shift in -4..4) yield(measure(grey, width, height, rough.lean + turn * 0.1, rough.middle + shift * 0.5))
        }.filterNotNull().maxByOrNull { it.step } ?: rough
        return line.lean.takeIf { abs(it) < STEEPEST && skyIsCalm(grey, width, line) }
    }

    private class Line(val lean: Double, val middle: Double, val step: Double)

    /** How much darker it is just below the line than just above, or null if it isn't so nearly all the way across. */
    private fun measure(grey: IntArray, width: Int, height: Int, lean: Double, middle: Double): Line? {
        val slope = tan(lean * PI / 180)
        var clear = 0
        var total = 0L
        for (x in 0 until width) {
            val y = (middle + slope * (x + 0.5 - width / 2.0)).toInt()
            if (y < 3 || y > height - 4) return null
            val step = (grey[(y - 2) * width + x] + grey[(y - 1) * width + x] - grey[(y + 1) * width + x] - grey[(y + 2) * width + x]) / 2
            if (step >= CLEAR) clear++
            total += step
        }
        return if (clear >= COVERED * width) Line(lean, middle, total.toDouble() / width) else null
    }

    private fun skyIsCalm(grey: IntArray, width: Int, line: Line): Boolean {
        val slope = tan(line.lean * PI / 180)
        var change = 0L
        var count = 0
        for (x in 0 until width - 1) {
            val end = (line.middle + slope * (x + 0.5 - width / 2.0)).toInt() - 4
            for (y in 0 until end) {
                change += abs(grey[y * width + x] - grey[y * width + x + 1])
                count++
            }
        }
        return count > 0 && change.toDouble() / count <= CALM
    }
}
