package dk.latedeveloper.rules

import kotlin.math.abs
import kotlin.math.pow

/** Pixels row by row as Android stores them: alpha, red, green, blue, with the sRGB curve. */
class Picture(val width: Int, val height: Int, val argb: IntArray)

/**
 * Draws the result of a recipe. Works on a preview and on the full original alike,
 * since a recipe has no sizes in pixels. A blurred background needs the [Depth] of the photo, and is left out without it. Runs on the processor, so it works in the background too.
 */
class Renderer(private val original: Picture, recipe: Recipe, depth: Depth? = null) {
    /** The size of the result. */
    val width = size(original.width, recipe.crop?.width)
    val height = size(original.height, recipe.crop?.height)

    private val geometry = Geometry(original.width.toDouble(), original.height.toDouble(), recipe.crop, recipe.touch)
    private val developer = Developer(recipe.balance, recipe.style)
    private val table = ColourTable(developer)
    private val clarity = recipe.balance.clarity
    private val surroundings = if (clarity > 0) Surroundings(original) else null
    /** About how much the light of the recipe brightens a channel, with 255 taken to 1. */
    private val toWhite = 2.0.pow(recipe.balance.exposure / 2.2) / 255
    /** How much of a detail the recipe takes where it is this light, as light fur is squeezed together towards white. */
    private val lost = if (clarity > 0) developer.lostDetail() else DoubleArray(0)
    private val bokeh = Bokeh.of(original, recipe.touch, depth)

    fun picture() = Picture(width, height, rows(0, height))

    /** Only the rows from [first] up to [end], so a large photo can be saved in strips. */
    fun rows(first: Int, end: Int): IntArray {
        val out = IntArray(width * (end - first))
        val exact = DoubleArray(3)
        val colour = DoubleArray(3)
        val fullWidth = original.width
        val fullHeight = original.height

        for (row in first until end) for (column in 0 until width) {
            val source = geometry.source(Point((column + 0.5) / width, (row + 0.5) / height))
            // Between four pixels of the original.
            val x = (source.x * fullWidth - 0.5).coerceIn(0.0, fullWidth - 1.0)
            val y = (source.y * fullHeight - 0.5).coerceIn(0.0, fullHeight - 1.0)
            val left = x.toInt()
            val top = y.toInt()
            val right = minOf(left + 1, fullWidth - 1)
            val bottom = minOf(top + 1, fullHeight - 1)
            val a = original.argb[top * fullWidth + left]
            val b = original.argb[top * fullWidth + right]
            val c = original.argb[bottom * fullWidth + left]
            val d = original.argb[bottom * fullWidth + right]
            var red = mix(a shr 16 and 255, b shr 16 and 255, c shr 16 and 255, d shr 16 and 255, x - left, y - top)
            var green = mix(a shr 8 and 255, b shr 8 and 255, c shr 8 and 255, d shr 8 and 255, x - left, y - top)
            var blue = mix(a and 255, b and 255, c and 255, d and 255, x - left, y - top)

            if (bokeh != null) {
                colour[0] = red
                colour[1] = green
                colour[2] = blue
                bokeh.over(source, colour)
                red = colour[0]
                green = colour[1]
                blue = colour[2]
            }

            if (surroundings != null) {
                val light = brightness(red, green, blue)
                val around = surroundings.at(source, light)
                val detail = light - around
                // What stands out as lighter gets less and less towards white, so clouds and hazy skies aren't washed out.
                val near = (light * toWhite).coerceAtMost(1.0)
                val room = if (detail > 0) 1 - near * near * near * near else 1.0
                // What stands out a lot already gets a smaller share, so wood grain and fur don't turn harsh.
                // What the recipe is about to take is given back first, so pale fur isn't washed out.
                val back = lost[around.toInt().coerceIn(0, 255)]
                val clearer = light + detail * room * (clarity * SOFT / (SOFT + abs(detail)) + back)
                // The same for all three, and never past the top of any, so the colour stays the same.
                val scale = if (light < 1) 1.0 else (clearer / light).coerceIn(0.0, 255 / maxOf(red, green, blue))
                red *= scale
                green *= scale
                blue *= scale
            }

            val stops = geometry.extraStops(source)
            out[(row - first) * width + column] = if (stops > 0) {
                developer.develop(red / 255, green / 255, blue / 255, stops, exact)
                pack(toByte(exact[0]), toByte(exact[1]), toByte(exact[2]))
            } else {
                table.at(red, green, blue)
            }
        }
        return out
    }

    private fun size(full: Int, share: Double?): Int = Math.floor(full * (share ?: 1.0) + 0.5).toInt().coerceAtLeast(1)

    private fun mix(a: Int, b: Int, c: Int, d: Int, x: Double, y: Double): Double {
        val top = a + (b - a) * x
        val bottom = c + (d - c) * x
        return top + (bottom - top) * y
    }
}

/** In a detail that stands out this much, from 0 to 255, clarity brings out half as much as in a faint one. */
private const val SOFT = 12.0

internal fun pack(red: Int, green: Int, blue: Int): Int = (255 shl 24) or (red shl 16) or (green shl 8) or blue

/** Results for evenly spaced colours, with the rest read in between. Much faster than the exact maths for millions of pixels. */
internal class ColourTable(developer: Developer) {
    private val values = FloatArray(SIZE * SIZE * SIZE * 3)

    init {
        val out = DoubleArray(3)
        val last = (SIZE - 1).toDouble()
        var i = 0
        for (red in 0 until SIZE) for (green in 0 until SIZE) for (blue in 0 until SIZE) {
            developer.develop(red / last, green / last, blue / last, 0.0, out)
            for (value in out) values[i++] = (value * 255).toFloat()
        }
    }

    /** The colour, from 0 to 255 in and packed out. */
    fun at(red: Double, green: Double, blue: Double): Int {
        val r = red * STEP
        val g = green * STEP
        val b = blue * STEP
        val r0 = minOf(r.toInt(), SIZE - 2)
        val g0 = minOf(g.toInt(), SIZE - 2)
        val b0 = minOf(b.toInt(), SIZE - 2)
        val start = ((r0 * SIZE + g0) * SIZE + b0) * 3
        val x = (r - r0).toFloat()
        val y = (g - g0).toFloat()
        val z = (b - b0).toFloat()
        return pack(between(start, x, y, z), between(start + 1, x, y, z), between(start + 2, x, y, z))
    }

    private fun between(i: Int, x: Float, y: Float, z: Float): Int {
        val near = side(i, y, z)
        return (near + (side(i + SIZE * SIZE * 3, y, z) - near) * x + 0.5f).toInt().coerceIn(0, 255)
    }

    private fun side(i: Int, y: Float, z: Float): Float {
        val low = values[i] + (values[i + 3] - values[i]) * z
        val next = i + SIZE * 3
        return low + (values[next] + (values[next + 3] - values[next]) * z - low) * y
    }

    private companion object {
        const val SIZE = 41
        const val STEP = (SIZE - 1) / 255.0
    }
}
