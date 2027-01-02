package dk.latedeveloper.rules

import kotlin.math.abs
import kotlin.math.cbrt
import kotlin.math.sqrt

/** How much of what can be seen in a photo its recipe changes. A copy that looks like the original is only the same photo twice. */
object Change {
    /** Rows to compare, spread over the photo. That is plenty, and much faster than all of them. */
    private const val ROWS = 48

    /** Whether a copy would be clearly another picture than [original]. A touch or another moment always makes it one. */
    fun isEnough(original: Picture, recipe: Recipe): Boolean =
        recipe.touch != null || recipe.moment != null || amount(original, recipe) >= 1

    /** Light, colour, crop and turn together, where 1 is enough. Leaves out the touch and the moment. */
    internal fun amount(original: Picture, recipe: Recipe): Double {
        val crop = recipe.crop ?: Crop(0.0, 0.0, 1.0, 1.0, 0.0)
        return colours(original, recipe) / Proposals.COPY_COLOUR +
            (1 - crop.width * crop.height) / Proposals.COPY_AREA_LOST + abs(crop.angle) / Proposals.COPY_DEGREES
    }

    /** How far the colours move, in hundredths of the way from black to white. Large changes count the most, so one in part of the photo isn't lost. */
    private fun colours(original: Picture, recipe: Recipe): Double {
        val renderer = Renderer(original, Recipe(balance = recipe.balance, style = recipe.style))
        val step = (original.height / ROWS).coerceAtLeast(1)
        val before = DoubleArray(3)
        val after = DoubleArray(3)
        var sum = 0.0
        var count = 0
        for (row in step / 2 until original.height step step) {
            val developed = renderer.rows(row, row + 1)
            for (column in 0 until original.width) {
                seen(original.argb[row * original.width + column], before)
                seen(developed[column], after)
                for (i in 0..2) sum += (before[i] - after[i]) * (before[i] - after[i])
            }
            count += original.width
        }
        return 100 * sqrt(sum / count)
    }

    private val light = DoubleArray(256) { toLight(it / 255.0) }

    /** A colour in Oklab, where the same distance looks about equally large everywhere. See https://bottosson.github.io/posts/oklab/. */
    private fun seen(argb: Int, out: DoubleArray) {
        val r = light[argb shr 16 and 255]
        val g = light[argb shr 8 and 255]
        val b = light[argb and 255]
        val l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        val m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        val s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        out[0] = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s
        out[1] = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s
        out[2] = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s
    }
}
