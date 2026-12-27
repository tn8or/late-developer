package dk.latedeveloper.rules

import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * The background as a lens would blur it: more the farther away it is, and with small lights turned into round discs.
 * Made on a small copy, and only laid over the photo where it is blurred.
 */
internal class Bokeh private constructor(private val width: Int, private val height: Int, private val radii: FloatArray, private val blurred: FloatArray) {
    /** Lays the blur at [place], from 0 to 1 in the photo, over [colour], which is red, green and blue from 0 to 255. */
    fun over(place: Point, colour: DoubleArray) {
        val x = (place.x * width - 0.5).coerceIn(0.0, width - 1.0)
        val y = (place.y * height - 0.5).coerceIn(0.0, height - 1.0)
        val left = x.toInt()
        val top = y.toInt()
        val a = top * width + left
        val b = top * width + min(left + 1, width - 1)
        val c = min(top + 1, height - 1) * width + left
        val d = c + b - a
        fun between(values: FloatArray, size: Int, channel: Int): Double {
            val upper = values[a * size + channel] + (values[b * size + channel] - values[a * size + channel]) * (x - left)
            val lower = values[c * size + channel] + (values[d * size + channel] - values[c * size + channel]) * (x - left)
            return upper + (lower - upper) * (y - top)
        }
        val share = ramp(between(radii, 1, 0), 0.3, 1.8)
        if (share > 0) for (channel in 0..2) colour[channel] += (between(blurred, 3, channel) - colour[channel]) * share
    }

    companion object {
        private const val SIZE = 800
        private const val SAMPLES = 300
        /** Less blur than this, in pixels of the small copy, is sharp. */
        private const val SHARP = 0.6
        private const val NETTING = 7

        /** Null if [touch] is something else, or nothing would be blurred. */
        fun of(picture: Picture, touch: Touch?, depth: Depth?): Bokeh? {
            if (touch?.kind != Touch.BOKEH || touch.focus == null || depth == null) return null
            val small = picture.shrunk(SIZE)
            val width = small.width
            val height = small.height
            val most = touch.strength * max(width, height)
            var radii = DoubleArray(width * height) { i ->
                most * behind(depth.at((i % width + 0.5) / width, (i / width + 0.5) / height), touch.focus)
            }
            if (touch.x != null && touch.y != null && touch.width != null && touch.height != null) {
                radii = withoutNetting(radii, width, height, Body(depth, Box(touch.x, touch.y, touch.width, touch.height)))
            }
            return Bokeh(width, height, FloatArray(radii.size) { radii[it].toFloat() }, blurred(small, radii))
        }

        /** The depth only half sees thin things such as wire netting. Away from the subject they are as blurred as what is behind them. */
        private fun withoutNetting(radii: DoubleArray, width: Int, height: Int, body: Body): DoubleArray {
            fun extreme(values: DoubleArray, most: Boolean): DoubleArray {
                fun along(values: DoubleArray, count: Int, step: Int) = DoubleArray(values.size) { i ->
                    val place = i / step % count
                    var found = values[i]
                    for (other in max(place - NETTING, 0)..min(place + NETTING, count - 1)) {
                        val value = values[i + (other - place) * step]
                        found = if (most) max(found, value) else min(found, value)
                    }
                    found
                }
                return along(along(values, width, 1), height, width)
            }
            val closed = extreme(extreme(radii, most = true), most = false)
            val subject = averaged(DoubleArray(radii.size) { i -> if (body.contains((i % width + 0.5) / width, (i / width + 0.5) / height)) 1.0 else 0.0 }, width, height, NETTING)
            return DoubleArray(radii.size) { radii[it] + (closed[it] - radii[it]) * (1 - min(subject[it] * 6, 1.0)) }
        }

        /** Red, green and blue from 0 to 255. Averaged as light, because that is what a lens does. */
        private fun blurred(small: Picture, radii: DoubleArray): FloatArray {
            val width = small.width
            val height = small.height
            val linear = DoubleArray(256) { (it / 255.0).let { v -> if (v <= 0.04045) v / 12.92 else ((v + 0.055) / 1.055).pow(2.4) } }
            val light = Array(3) { channel -> DoubleArray(width * height) { linear[small.argb[it] shr (16 - 8 * channel) and 255] } }
            val (red, green, blue) = light
            // Small spots much brighter than what is around them count for more, so they become discs.
            val bright = DoubleArray(width * height) { brightness(red[it], green[it], blue[it]) }
            val around = averaged(bright, width, height, 12)
            val shine = DoubleArray(width * height) { 1 + 9 * ramp(bright[it] - around[it], 0.2, 0.55) * ramp(bright[it], 0.3, 0.7) }
            val turnX = DoubleArray(SAMPLES) { cos(it * 2.399963) }
            val turnY = DoubleArray(SAMPLES) { sin(it * 2.399963) }

            val out = FloatArray(width * height * 3)
            for (y in 0 until height) for (x in 0 until width) {
                val i = y * width + x
                val own = radii[i]
                if (own < 0.3) continue   // never shown
                val radius = max(own, 1.0)
                val samples = (4 * radius * radius).toInt().coerceIn(16, SAMPLES)
                var total = 0.0
                var r = 0.0
                var g = 0.0
                var b = 0.0
                for (k in 0 until samples) {
                    val away = sqrt((k + 0.5) / samples) * radius
                    val column = Math.floor(x + turnX[k] * away + 0.5).toInt()
                    val row = Math.floor(y + turnY[k] * away + 0.5).toInt()
                    if (column < 0 || row < 0 || column >= width || row >= height) continue
                    val j = row * width + column
                    // What is sharp never bleeds into what is behind it.
                    if (radii[j] < SHARP) continue
                    // It only reaches as far as its own blur does, and a light far behind doesn't shine over what is nearer.
                    var weight = (radii[j] - away + 1).coerceIn(0.02, 1.0)
                    if (radii[j] <= own * 1.15) weight *= shine[j]
                    total += weight
                    r += weight * red[j]
                    g += weight * green[j]
                    b += weight * blue[j]
                }
                if (total == 0.0) { total = 1.0; r = red[i]; g = green[i]; b = blue[i] }
                out[i * 3] = back(r / total)
                out[i * 3 + 1] = back(g / total)
                out[i * 3 + 2] = back(b / total)
            }
            // Next to what is blurred, for the places in between.
            for (i in radii.indices) if (radii[i] < 0.3) for (channel in 0..2) out[i * 3 + channel] = (small.argb[i] shr (16 - 8 * channel) and 255).toFloat()
            return out
        }

        private fun back(light: Double): Float = ((if (light <= 0.0031308) light * 12.92 else 1.055 * light.pow(1 / 2.4) - 0.055) * 255).toFloat()

        /** The average of the square around each value, or of the part of it that is inside. */
        private fun averaged(values: DoubleArray, width: Int, height: Int, reach: Int): DoubleArray {
            fun along(values: DoubleArray, count: Int, step: Int): DoubleArray {
                val out = DoubleArray(values.size)
                val sums = DoubleArray(count + 1)
                for (start in values.indices) if (start / step % count == 0) {
                    for (k in 0 until count) sums[k + 1] = sums[k] + values[start + k * step]
                    for (k in 0 until count) {
                        val first = max(k - reach, 0)
                        val end = min(k + reach + 1, count)
                        out[start + k * step] = (sums[end] - sums[first]) / (end - first)
                    }
                }
                return out
            }
            return along(along(values, width, 1), height, width)
        }
    }
}
