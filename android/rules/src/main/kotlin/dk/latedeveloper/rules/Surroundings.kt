package dk.latedeveloper.rules

/** From 0 to 255, like the channels. */
internal fun brightness(red: Double, green: Double, blue: Double): Double = 0.2126 * red + 0.7152 * green + 0.0722 * blue

/**
 * How bright it is around each place in a photo. Where there is a strong edge, it follows the edge, so clarity draws
 * no light rims around things (a guided filter, He, Sun and Tang). Made on a small copy, so it costs little for a large photo.
 */
internal class Surroundings(picture: Picture) {
    private val shrink = minOf(SIZE / maxOf(picture.width, picture.height).toDouble(), 1.0)
    private val width = (picture.width * shrink + 0.5).toInt().coerceAtLeast(1)
    private val height = (picture.height * shrink + 0.5).toInt().coerceAtLeast(1)

    /** The surroundings are the brightness itself times [share], plus [rest]. */
    private val share: DoubleArray
    private val rest: DoubleArray

    init {
        val small = small(picture)
        val mean = blurred(small)
        val meanOfSquares = blurred(DoubleArray(small.size) { small[it] * small[it] })
        val shares = DoubleArray(small.size) { i ->
            val variance = (meanOfSquares[i] - mean[i] * mean[i]).coerceAtLeast(0.0)
            variance / (variance + EDGE * EDGE)
        }
        share = blurred(shares)
        rest = blurred(DoubleArray(small.size) { mean[it] * (1 - shares[it]) })
    }

    /** [place] is from 0 to 1 in the photo, and [light] the brightness there. */
    fun at(place: Point, light: Double): Double {
        val x = (place.x * width - 0.5).coerceIn(0.0, width - 1.0)
        val y = (place.y * height - 0.5).coerceIn(0.0, height - 1.0)
        val left = x.toInt()
        val top = y.toInt()
        val right = minOf(left + 1, width - 1)
        val bottom = minOf(top + 1, height - 1)
        fun between(values: DoubleArray): Double {
            val upper = values[top * width + left] + (values[top * width + right] - values[top * width + left]) * (x - left)
            val lower = values[bottom * width + left] + (values[bottom * width + right] - values[bottom * width + left]) * (x - left)
            return upper + (lower - upper) * (y - top)
        }
        return between(share) * light + between(rest)
    }

    /** Each value is the average of the pixels that fall in it. */
    private fun small(picture: Picture): DoubleArray {
        val sums = DoubleArray(width * height)
        val counts = IntArray(width * height)
        for (y in 0 until picture.height) {
            val row = (y.toLong() * height / picture.height).toInt() * width
            for (x in 0 until picture.width) {
                val pixel = picture.argb[y * picture.width + x]
                val i = row + (x.toLong() * width / picture.width).toInt()
                sums[i] += brightness((pixel shr 16 and 255).toDouble(), (pixel shr 8 and 255).toDouble(), (pixel and 255).toDouble())
                counts[i]++
            }
        }
        return DoubleArray(sums.size) { sums[it] / counts[it] }
    }

    /** The average of the square around each value, or of the part of it that is inside the photo. */
    private fun blurred(values: DoubleArray): DoubleArray = averaged(averaged(values, width, 1), height, width)

    /** Along lines of [count] values that lie [step] apart. */
    private fun averaged(values: DoubleArray, count: Int, step: Int): DoubleArray = DoubleArray(values.size) { i ->
        val place = i / step % count
        val first = maxOf(place - REACH, 0)
        val last = minOf(place + REACH, count - 1)
        var sum = 0.0
        for (other in first..last) sum += values[i + (other - place) * step]
        sum / (last - first + 1)
    }

    private companion object {
        /** The longer side of the small copy. */
        const val SIZE = 256
        const val REACH = 4
        /** Differences much larger than this, from 0 to 255, are edges and not detail. */
        const val EDGE = 25.5
    }
}
