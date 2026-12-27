package dk.latedeveloper.rules

import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min

/**
 * How likely it is that a whole photo is shaken or out of focus, from 0 to 1.
 *
 * Sharp edges change a lot from one pixel to the next, smeared ones only over a longer way. That is measured in each
 * of 64 fields and four directions, and a small judge weighs the measurements. A photo with one sharp part, such as
 * a face in front of a blurred background, is not shaken. `tools/shaken` tells how the judge was made.
 */
object Shaken {
    /** The longer side in pixels. A smear too short to see here doesn't show on a screen either. */
    private const val MEASURED_AT = 512
    /** The longer side of the picture to give it. Phones shrink photos in different ways, and from here [chance] does it itself. */
    const val READ_AT = 1024
    private const val FIELDS = 8
    private const val REACH = 4
    /** Changes smaller than this say more about noise than about edges. */
    private const val ENOUGH_CONTRAST = 60.0

    fun chance(picture: Picture): Double {
        val small = picture.shrunk(MEASURED_AT)
        return if (min(small.width, small.height) < 32) 0.0 else measure(small)?.let(::judge) ?: 0.0
    }

    internal fun judge(measured: List<Double>): Double = 1 / (1 + exp(-trees.fold(START) { sum, tree -> sum + tree.value(measured) }))

    /** The numbers the judge looks at. Null for a photo without a single clear edge, such as fog, where nobody can tell. */
    internal fun measure(picture: Picture): List<Double>? {
        val width = picture.width
        val light = DoubleArray(picture.argb.size) { i ->
            val p = picture.argb[i]
            0.2126 * (p shr 16 and 255) + 0.7152 * (p shr 8 and 255) + 0.0722 * (p and 255)
        }
        val rows = List(FIELDS + 1) { REACH + (picture.height - 2 * REACH) * it / FIELDS }
        val columns = List(FIELDS + 1) { REACH + (width - 2 * REACH) * it / FIELDS }

        // For each field and direction: how much the light changes over one, two and four pixels.
        val near = mutableListOf<List<Double>>()
        val middle = mutableListOf<List<Double>>()
        val far = mutableListOf<List<Double>>()
        for (row in 0 until FIELDS) for (column in 0 until FIELDS) {
            val count = ((rows[row + 1] - rows[row]) * (columns[column + 1] - columns[column])).toDouble()
            val changes = listOf(1, width, width + 1, width - 1).map { step ->
                var one = 0.0
                var two = 0.0
                var four = 0.0
                for (y in rows[row] until rows[row + 1]) for (i in y * width + columns[column] until y * width + columns[column + 1]) {
                    val here = light[i]
                    val a = light[i + step] - here
                    val b = light[i + 2 * step] - here
                    val c = light[i + 4 * step] - here
                    one += a * a
                    two += b * b
                    four += c * c
                }
                Triple(one / count, two / count, four / count)
            }
            near += changes.map { it.first }
            middle += changes.map { it.second }
            far += changes.map { it.third }
        }

        val contrast = far.map { it.max() }
        val clear = contrast.indices.filter { contrast[it] > ENOUGH_CONTRAST }
        if (clear.isEmpty()) return null
        val telling = if (clear.size >= 3) clear else contrast.indices.sortedByDescending { contrast[it] }.take(3)

        val sharpness = telling.map { field -> near[field].zip(far[field]) { a, b -> a / (b + 4) } }
        val least = sharpness.map { it.min() }
        val most = sharpness.map { it.max() }
        val leastOverTwo = telling.map { field -> middle[field].zip(far[field]) { a, b -> a / (b + 4) }.min() }
        val overOne = telling.map { near[it].sum() / (far[it].sum() + 16) }
        val overTwo = telling.map { middle[it].sum() / (far[it].sum() + 16) }
        val uneven = least.zip(most) { a, b -> (b + 0.01) / (a + 0.01) }
        return listOf(least, most, overOne, overTwo, leastOverTwo).flatMap { values -> listOf(0.1, 0.5, 0.8, 0.95).map { at(it, values) } } +
            listOf(at(0.5, uneven), clear.size.toDouble() / contrast.size, contrast.sum() / contrast.size)
    }

    /** The value that a share of the others are below, between two of them if need be. */
    private fun at(share: Double, values: List<Double>): Double {
        val sorted = values.sorted()
        val place = share * (sorted.size - 1)
        val below = place.toInt()
        val above = min(below + 1, sorted.size - 1)
        return sorted[below] + (sorted[above] - sorted[below]) * (place - below)
    }

    private sealed interface Tree {
        fun value(measured: List<Double>): Double
    }

    private class Leaf(val value: Double) : Tree {
        override fun value(measured: List<Double>) = value
    }

    private class Split(val measurement: Int, val limit: Double, val below: Tree, val above: Tree) : Tree {
        override fun value(measured: List<Double>) = (if (measured[measurement] <= limit) below else above).value(measured)
    }

    /** `3<0.5 below above` or `=0.2`. */
    private fun tree(words: Iterator<String>): Tree {
        val word = words.next()
        if (word.startsWith("=")) return Leaf(word.drop(1).toDouble())
        val (measurement, limit) = word.split("<")
        return Split(measurement.toInt(), limit.toDouble(), tree(words), tree(words))
    }

    private const val START = -0.3936
    private val trees = SHAKEN_TREES.trim().lines().map { tree(it.trim().split(" ").iterator()) }
}

/** Averages, so nothing falls between the pixels. A smaller picture stays as it is. */
internal fun Picture.shrunk(longest: Int): Picture {
    val side = max(width, height)
    if (side <= longest) return this
    val newWidth = max(1, width * longest / side)
    val newHeight = max(1, height * longest / side)
    val out = IntArray(newWidth * newHeight)
    for (y in 0 until newHeight) {
        val top = y * height / newHeight
        val bottom = max(top + 1, (y + 1) * height / newHeight)
        for (x in 0 until newWidth) {
            val left = x * width / newWidth
            val right = max(left + 1, (x + 1) * width / newWidth)
            var red = 0
            var green = 0
            var blue = 0
            for (row in top until bottom) for (column in left until right) {
                val pixel = argb[row * width + column]
                red += pixel shr 16 and 255
                green += pixel shr 8 and 255
                blue += pixel and 255
            }
            val n = (bottom - top) * (right - left)
            out[y * newWidth + x] = (255 shl 24) or (red / n shl 16) or (green / n shl 8) or blue / n
        }
    }
    return Picture(newWidth, newHeight, out)
}
