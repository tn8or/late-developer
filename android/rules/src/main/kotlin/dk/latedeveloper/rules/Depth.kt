package dk.latedeveloper.rules

import kotlin.math.abs

/** How near everything in a photo is, from 0 (endlessly far away) to 1 (the nearest there is), row by row. */
class Depth(val width: Int, val height: Int, private val near: FloatArray) {
    init { require(near.size == width * height) }

    /** Between the values around a place, which is from 0 to 1 in the photo. */
    fun at(x: Double, y: Double): Double {
        val column = (x * width - 0.5).coerceIn(0.0, width - 1.0)
        val row = (y * height - 0.5).coerceIn(0.0, height - 1.0)
        val left = column.toInt()
        val top = row.toInt()
        val right = minOf(left + 1, width - 1)
        val bottom = minOf(top + 1, height - 1)
        fun value(x: Int, y: Int) = near[y * width + x].toDouble()
        val upper = value(left, top) + (value(right, top) - value(left, top)) * (column - left)
        val lower = value(left, bottom) + (value(right, bottom) - value(left, bottom)) * (column - left)
        return upper + (lower - upper) * (row - top)
    }

    /** The value that this share of all places is farther away than. */
    internal fun share(share: Double): Double = near.sortedArray().let { it[((it.size - 1) * share).toInt()].toDouble() }

    companion object {
        /** From a model's answer, where 0 is endlessly far away and the rest has no fixed scale. Null if it saw no difference. */
        fun of(width: Int, height: Int, answer: FloatArray): Depth? {
            val nearest = answer.max()
            if (!(nearest > 0 && nearest.isFinite())) return null
            return Depth(width, height, FloatArray(answer.size) { (answer[it] / nearest).coerceIn(0f, 1f) })
        }
    }
}

/**
 * How far behind [limit] something is, from 0 to 1, where 1 is as far as can be. A lens blurs in the same proportion.
 * A little behind is not counted, because the depth is not that exact.
 */
internal fun behind(near: Double, limit: Double): Double = ((limit - 0.03 - near) / limit).coerceIn(0.0, 1.0)

/** The body of the subject: what hangs together in the middle of its [box], without a jump in depth. */
internal class Body(depth: Depth, val box: Box) {
    private val inside = BooleanArray(SIZE * SIZE)
    /** How near the middle of it is. */
    val near: Double
    /** Nearly all of it is nearer than this. */
    val limit: Double
    /** Most of it is nearer than this. A lens that is set on it lets the far end go soft. */
    val focus: Double

    init {
        val values = DoubleArray(SIZE * SIZE) { depth.at(x(it), y(it)) }
        val core = values.indices.filter { across(it).let { x -> x * x } + down(it).let { y -> y * y } < 0.3 }
        val from = nearPart(core.map { values[it] }.sorted())
        near = core.map { values[it] }.filter { it >= from }.sorted().let { it[it.size / 2] }

        val next = ArrayDeque<Int>()
        for (i in core) if (values[i] >= from) { inside[i] = true; next += i }
        while (next.isNotEmpty()) {
            val i = next.removeFirst()
            fun reach(j: Int) {
                if (!inside[j] && abs(values[j] - values[i]) < 0.02 * near && values[j] > 0.45 * near) { inside[j] = true; next += j }
            }
            if (i % SIZE > 0) reach(i - 1)
            if (i % SIZE < SIZE - 1) reach(i + 1)
            if (i >= SIZE) reach(i - SIZE)
            if (i < SIZE * (SIZE - 1)) reach(i + SIZE)
        }
        val body = values.indices.filter { inside[it] }.map { values[it] }.sorted()
        limit = body[(body.size * 0.05).toInt()]
        focus = body[(body.size * 0.25).toInt()]
    }

    /** The places in the photo that belong to it. */
    fun forEach(action: (x: Double, y: Double) -> Unit) { for (i in inside.indices) if (inside[i]) action(x(i), y(i)) }

    fun contains(x: Double, y: Double): Boolean {
        val column = Math.floor((x - box.x) / box.width * SIZE).toInt()
        val row = Math.floor((y - box.y) / box.height * SIZE).toInt()
        return column in 0 until SIZE && row in 0 until SIZE && inside[row * SIZE + column]
    }

    private fun x(i: Int) = box.x + box.width * (i % SIZE + 0.5) / SIZE
    private fun y(i: Int) = box.y + box.height * (i / SIZE + 0.5) / SIZE
    private fun across(i: Int) = (i % SIZE + 0.5) / SIZE * 2 - 1
    private fun down(i: Int) = (i / SIZE + 0.5) / SIZE * 2 - 1

    private companion object {
        const val SIZE = 160

        /** Where the near part begins, if the values fall in two parts far from each other (Otsu's method). Otherwise 0. */
        fun nearPart(sorted: List<Double>): Double {
            val sums = sorted.runningFold(0.0, Double::plus)
            fun low(count: Int) = sums[count] / count
            fun high(count: Int) = (sums.last() - sums[count]) / (sorted.size - count)
            val best = (sorted.size / 20 until sorted.size * 19 / 20).maxBy { count ->
                val gap = high(count) - low(count)
                gap * gap * count * (sorted.size - count)
            }
            return if (high(best) - low(best) > 0.6 * high(best)) sorted[best] else 0.0
        }
    }
}
