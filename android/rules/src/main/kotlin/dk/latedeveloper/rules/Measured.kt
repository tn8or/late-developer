package dk.latedeveloper.rules

import kotlin.math.ceil
import kotlin.math.floor

/** 0 to 255 per channel, with the sRGB curve. */
data class Colour(val red: Int, val green: Int, val blue: Int)

/** Light and colour in a photo, measured on a small copy. All from 0 to 1. */
data class Measured(
    /** Brightness that 5, 25, 50 and 95 percent of the photo is at or below. */
    val p5: Double, val p25: Double, val p50: Double, val p95: Double,
    val saturation: Double,
    val red: Double, val green: Double, val blue: Double,
) {
    val values: List<Double> get() = listOf(p5, p25, p50, p95, saturation, red, green, blue)

    companion object {
        /** [pixels] must not be empty. */
        fun of(pixels: List<Colour>): Measured {
            val histogram = IntArray(256)
            var red = 0L
            var green = 0L
            var blue = 0L
            var saturation = 0.0
            for (p in pixels) {
                histogram[floor(0.2126 * p.red + 0.7152 * p.green + 0.0722 * p.blue + 0.5).toInt()]++
                red += p.red
                green += p.green
                blue += p.blue
                val max = maxOf(p.red, p.green, p.blue)
                if (max > 0) saturation += (max - minOf(p.red, p.green, p.blue)) / max.toDouble()
            }
            fun percentile(share: Double): Double {
                var count = 0
                val value = histogram.indices.first { count += histogram[it]; count >= share * pixels.size }
                return value / 255.0
            }
            val n = pixels.size.toDouble()
            return Measured(
                percentile(0.05), percentile(0.25), percentile(0.5), percentile(0.95),
                saturation / n, red / n / 255, green / n / 255, blue / n / 255,
            )
        }

        /** The photos of a series taken together. */
        fun average(all: List<Measured>): Measured {
            val v = List(8) { i -> all.sumOf { it.values[i] } / all.size }
            return Measured(v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7])
        }
    }
}

/** How light a face is, from 0 to 1: the median of its middle half each way, without hair and background. [face] is a part of the picture. */
fun Picture.lightOfFace(face: Box): Double {
    fun middle(start: Double, length: Double, size: Int): IntRange {
        val from = ((start + length / 4) * size).toInt().coerceIn(0, size - 1)
        return from until ceil((start + length * 3 / 4) * size).toInt().coerceIn(from + 1, size)
    }
    val columns = middle(face.x, face.width, width)
    val rows = middle(face.y, face.height, height)
    // Some thousand pixels are plenty.
    val step = (minOf(columns.count(), rows.count()) / 50).coerceAtLeast(1)
    return Measured.of(rows.step(step).flatMap { y ->
        columns.step(step).map { x -> argb[y * width + x].let { Colour(it shr 16 and 255, it shr 8 and 255, it and 255) } }
    }).p50
}
