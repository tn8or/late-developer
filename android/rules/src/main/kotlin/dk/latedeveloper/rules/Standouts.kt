package dk.latedeveloper.rules

import kotlin.math.abs

/**
 * Things of another colour than the calm ground they lie on, like a toy on a lawn. The platforms only know people, animals
 * and what is in front, so without this a closer crop may cut such a thing in half.
 */
object Standouts {
    /** Boxes for [Scene.clutter]. None if the photo has no calm ground, since then nothing in it stands out by its colour. */
    fun of(picture: Picture): List<Box> {
        val shrink = minOf(SIZE / maxOf(picture.width, picture.height).toDouble(), 1.0)
        val width = (picture.width * shrink + 0.5).toInt().coerceAtLeast(1)
        val height = (picture.height * shrink + 0.5).toInt().coerceAtLeast(1)
        val sums = Array(3) { DoubleArray(width * height) }
        val counts = IntArray(width * height)
        for (y in 0 until picture.height) {
            val row = (y.toLong() * height / picture.height).toInt() * width
            for (x in 0 until picture.width) {
                val pixel = picture.argb[y * picture.width + x]
                val i = row + (x.toLong() * width / picture.width).toInt()
                sums[0][i] += (pixel shr 16 and 255) / 255.0
                sums[1][i] += (pixel shr 8 and 255) / 255.0
                sums[2][i] += (pixel and 255) / 255.0
                counts[i]++
            }
        }
        // Colour without light, so a shadow on the lawn is still lawn. In the dark, colours can't be told.
        val top = DoubleArray(counts.size) { i -> sums.maxOf { it[i] } / counts[i] }
        val redness = Shade(DoubleArray(counts.size) { i -> (sums[0][i] - sums[1][i]) / counts[i] / maxOf(top[i], DARK) })
        val warmth = Shade(DoubleArray(counts.size) { i -> ((sums[0][i] + sums[1][i]) / 2 - sums[2][i]) / counts[i] / maxOf(top[i], DARK) })
        if (redness.usual > 0.05 || warmth.usual > 0.1) return emptyList()
        val isOther = BooleanArray(counts.size) { top[it] > DARK && (redness.isFar(it, 0.12) || warmth.isFar(it, 0.25)) }
        if (isOther.count { it } > MOST * isOther.size) return emptyList()

        val found = (isOther.indices).mapNotNull { if (isOther[it]) thing(it, isOther, width, height) else null }
        // Many of them is a busy place, and there a crop always cuts something.
        return if (found.size > 4) emptyList() else found
    }

    /** What hangs together with [start], which is then taken out. Null if it is too small or large, or already cut by the photo's edge. */
    private fun thing(start: Int, isOther: BooleanArray, width: Int, height: Int): Box? {
        val left = ArrayDeque(listOf(start))
        isOther[start] = false
        var size = 0
        var (x0, x1) = width to -1
        var (y0, y1) = height to -1
        while (left.isNotEmpty()) {
            val i = left.removeLast()
            val x = i % width
            val y = i / width
            size++
            x0 = minOf(x0, x); x1 = maxOf(x1, x); y0 = minOf(y0, y); y1 = maxOf(y1, y)
            for (v in maxOf(y - 1, 0)..minOf(y + 1, height - 1)) for (u in maxOf(x - 1, 0)..minOf(x + 1, width - 1)) {
                if (isOther[v * width + u]) { isOther[v * width + u] = false; left.addLast(v * width + u) }
            }
        }
        val share = size.toDouble() / (width * height)
        if (share < 0.004 || share > 0.08 || x0 == 0 || y0 == 0 || x1 == width - 1 || y1 == height - 1) return null
        // Its edges fall between the pixels of the small copy.
        return Box((x0 - 1.0) / width, (y0 - 1.0) / height, (x1 - x0 + 3.0) / width, (y1 - y0 + 3.0) / height)
    }

    /** One way colours differ. [usual] is how far a pixel usually is from the middle one. */
    private class Shade(values: DoubleArray) {
        private val away = middle(values).let { middle -> DoubleArray(values.size) { abs(values[it] - middle) } }
        val usual = middle(away)

        fun isFar(i: Int, least: Double) = away[i] > maxOf(least, 4 * usual)

        private fun middle(values: DoubleArray) = values.sortedArray()[values.size / 2]
    }

    /** The longer side of the small copy. */
    private const val SIZE = 64
    private const val DARK = 0.25
    /** Of the photo. With more, it isn't something on a ground. */
    private const val MOST = 0.2
}
