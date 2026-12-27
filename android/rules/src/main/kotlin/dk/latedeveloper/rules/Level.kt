package dk.latedeveloper.rules

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Finds how much a photo leans from the things in it that stand upright, such as posts, walls and door frames.
 *
 * Upright lines are the ones to trust. Level ones run away from the camera and lean in a photo that is held straight,
 * so they only back up what the upright ones say. Upright lines lean too when the camera looks up or down, but then
 * to opposite sides left and right of the middle. Whenever the lines could also come from a photo that is held
 * straight, the answer is null.
 */
object Level {
    /** Degrees the photo leans clockwise, or null when it can't be told. */
    fun of(picture: Picture): Double? {
        val finder = LineFinder(picture)
        return exact(finder.clear()) ?: rough(finder.all())
    }

    /** From long, clear lines that agree within a degree. */
    private fun exact(lines: List<Line>): Double? {
        val (uprights, levels) = lines.partition { it.isUpright }
        val all = uprights.sumOf { it.length }
        if (all < FEW) return null
        val fit = Fit.best(uprights, 1.0)
        val agree = uprights.filter(fit::isNear)
        val length = agree.sumOf { it.length }
        if (length < SHARE * all) return null
        val straight = Fit.straight(1.0).maxOf { it.length(uprights) }

        // Level lines that lean just as much, at right angles to the upright ones.
        val backing = levels.sumOf { if (abs(it.lean - fit.lean) <= 1.5) it.length else 0.0 }
        val isBacked = backing >= SOME && backing >= SHARE * levels.sumOf { it.length }
        // A leaning post in front of a house that isn't.
        if (abs(fit.lean) > 2 && levels.sumOf { if (abs(it.lean) <= 1) it.length else 0.0 } > max(FEW, backing)) return null
        if (isBacked && backing >= 1 && straight <= DOUBT * (length + backing) && length >= FEW) return fit.lean

        // One leaning thing, such as a pair of skis, says nothing about the photo.
        val isSpread = agree.maxOf { it.x } - agree.minOf { it.x } >= APART
        return fit.lean.takeIf { (isSpread || isBacked) && length >= (if (isBacked) SOME else MANY) && straight <= DOUBT * length }
    }

    /**
     * From many short or faint lines, as in a crate with uneven walls. They must lean the same way
     * on both sides of the middle, which perspective alone never does, and level lines must back them up.
     */
    private fun rough(lines: List<Line>): Double? {
        val (uprights, levels) = lines.partition { it.isUpright }
        val sides = uprights.partition { it.x < 0 }.toList()
        if (sides.any { side -> side.sumOf { it.length } < SOME }) return null
        /** Of the side it fits worst. */
        fun share(fit: Fit) = sides.minOf { side -> fit.length(side) / side.sumOf { it.length } }

        val fit = Fit.best(uprights, LOOSE)
        if (abs(fit.lean) < LOOSE || share(fit) < SHARE || Fit.straight(LOOSE).any { share(it) > DOUBT * share(fit) }) return null
        val sameWay = sides.all { side -> side.sumOf { if (fit.isNear(it) && it.lean * fit.lean > 0) it.length else 0.0 } >= FEW }
        val backing = levels.sumOf { if (abs(it.lean - fit.lean) <= LOOSE) it.length else 0.0 }
        return fit.lean.takeIf { sameWay && backing >= SOME }
    }

    /** The upright lines lean [lean] in the middle of the photo, and [fan] more for each longer side to the right. */
    private class Fit(val lean: Double, val fan: Double, val near: Double) {
        fun isNear(line: Line) = abs(line.lean - lean - fan * line.x) <= near
        fun length(lines: List<Line>) = lines.sumOf { if (isNear(it)) it.length else 0.0 }

        fun refined(lines: List<Line>): Fit {
            val agree = lines.filter(::isNear)
            val weight = agree.sumOf { it.length }
            if (weight == 0.0) return this
            val x = agree.sumOf { it.length * it.x } / weight
            val lean = agree.sumOf { it.length * it.lean } / weight
            // The small number keeps the fan near nothing when the lines stand close together.
            val spread = agree.sumOf { it.length * (it.x - x) * (it.x - x) } / weight + 0.002
            val fan = agree.sumOf { it.length * (it.x - x) * (it.lean - lean) } / weight / spread
            return Fit(lean - fan * x, fan, near)
        }

        companion object {
            private const val STEEPEST = 20
            private const val FANS = 10
            private const val FAN = 3.0

            fun best(lines: List<Line>, near: Double): Fit {
                var best = Fit(0.0, 0.0, near)
                var most = 0.0
                for (turn in -STEEPEST * 2..STEEPEST * 2) for (step in -FANS..FANS) {
                    val fit = Fit(turn / 2.0, step * FAN, near)
                    val score = fit.length(lines) * (1 - abs(step) * 0.02)
                    if (score > most + 1e-9) {
                        best = fit
                        most = score
                    }
                }
                repeat(3) { best = best.refined(lines) }
                return best
            }

            /** All the ways upright lines can lean in a photo held straight, whether the camera looks up or down. */
            fun straight(near: Double): List<Fit> = (-2..2).flatMap { turn -> (-FANS..FANS).map { Fit(turn / 2.0, it * FAN, near) } }
        }
    }

    // Lengths are in longer sides of the photo.
    private const val FEW = 0.25
    private const val SOME = 0.5
    private const val MANY = 1.0
    private const val APART = 0.2
    private const val SHARE = 0.5       // of all the lines of the same kind
    private const val DOUBT = 0.6       // of the lines that agree
    private const val LOOSE = 3.0       // degrees
}

/** A straight edge in a photo. Lengths and places are in longer sides of the photo, with the middle at 0. */
private class Line(val isUpright: Boolean, val lean: Double, val length: Double, val x: Double)

/** Finds straight edges that are nearly upright or nearly level: neighbours that change from dark to light the same way. */
private class LineFinder(picture: Picture) {
    private val longer = minOf(SIZE, max(picture.width, picture.height))
    private val width = picture.width * longer / max(picture.width, picture.height)
    private val height = picture.height * longer / max(picture.width, picture.height)
    private val across = IntArray(width * height)
    private val down = IntArray(width * height)
    private val strength = IntArray(width * height)

    init {
        if (width >= SMALLEST && height >= SMALLEST) {
            val grey = grey(picture)
            for (y in 1 until height - 1) for (x in 1 until width - 1) {
                val i = y * width + x
                val dx = grey[i - width + 1] + 2 * grey[i + 1] + grey[i + width + 1] - grey[i - width - 1] - 2 * grey[i - 1] - grey[i + width - 1]
                val dy = grey[i + width - 1] + 2 * grey[i + width] + grey[i + width + 1] - grey[i - width - 1] - 2 * grey[i - width] - grey[i - width + 1]
                val size = max(abs(dx), abs(dy))
                if (minOf(abs(dx), abs(dy)) > SLANT * size) continue
                across[i] = dx
                down[i] = dy
                strength[i] = size
            }
        }
    }

    /** The long, clear ones. */
    fun clear(): List<Line> = lines(CLEAR, LONG, BooleanArray(width * height))

    /** Short and faint ones too. The clear ones go first, so they don't melt into their surroundings. */
    fun all(): List<Line> {
        val used = BooleanArray(width * height)
        return lines(CLEAR, SHORT, used) + lines(FAINT, SHORT, used)
    }

    private fun lines(least: Int, shortest: Double, used: BooleanArray): List<Line> {
        // The strongest first, so a line starts where it is surest.
        val byStrength = Array(LEVELS) { ArrayList<Int>() }
        for (i in strength.indices) if (strength[i] >= least) byStrength[minOf(strength[i] / 8, LEVELS - 1)] += i

        val lines = mutableListOf<Line>()
        for (level in byStrength.reversed()) for (seed in level) {
            if (!used[seed]) line(grow(seed, least, used), shortest, abs(across[seed]) > abs(down[seed]))?.let(lines::add)
        }
        return lines
    }

    /** The edge pixels that hang together with [seed] and point the same way. */
    private fun grow(seed: Int, least: Int, used: BooleanArray): List<Int> {
        val found = arrayListOf(seed)
        used[seed] = true
        val length = sqrt((across[seed].toDouble() * across[seed] + down[seed].toDouble() * down[seed]))
        var x = across[seed] / length
        var y = down[seed] / length
        var next = 0
        while (next < found.size) {
            val at = found[next++]
            for (row in -1..1) for (column in -1..1) {
                val i = at + row * width + column
                if (used[i] || strength[i] < least) continue
                val size = sqrt(across[i].toDouble() * across[i] + down[i].toDouble() * down[i])
                if (across[i] * x + down[i] * y < ALIKE * size * sqrt(x * x + y * y)) continue
                used[i] = true
                found += i
                x += across[i] / size
                y += down[i] / size
            }
        }
        return found
    }

    private fun line(pixels: List<Int>, shortest: Double, isUpright: Boolean): Line? {
        if (pixels.size < shortest * longer) return null
        val n = pixels.size.toDouble()
        val x = pixels.sumOf { it % width } / n
        val y = pixels.sumOf { it / width } / n
        var xx = 0.0
        var yy = 0.0
        var xy = 0.0
        for (i in pixels) {
            val dx = i % width - x
            val dy = i / width - y
            xx += dx * dx
            yy += dy * dy
            xy += dx * dy
        }
        // The way the pixels stretch the most.
        val angle = atan2(2 * xy, xx - yy) / 2
        val alongX = cos(angle)
        val alongY = sin(angle)
        var first = 0.0
        var last = 0.0
        var off = 0.0
        for (i in pixels) {
            val dx = i % width - x
            val dy = i / width - y
            val along = dx * alongX + dy * alongY
            first = minOf(first, along)
            last = maxOf(last, along)
            off += (dy * alongX - dx * alongY) * (dy * alongX - dx * alongY)
        }
        val length = (last - first) / longer
        if (length < shortest || sqrt(off / n) > THICKEST) return null
        var lean = angle * 180 / PI
        if (isUpright) lean += if (lean < 0) 90 else -90
        if (abs(lean) > 30) return null
        return Line(isUpright, lean, length, (x + 0.5 - width / 2.0) / longer)
    }

    /** Averages when it shrinks. */
    private fun grey(picture: Picture): IntArray {
        val out = IntArray(width * height)
        for (y in 0 until height) {
            val top = y * picture.height / height
            val bottom = max(top + 1, (y + 1) * picture.height / height)
            for (x in 0 until width) {
                val left = x * picture.width / width
                val right = max(left + 1, (x + 1) * picture.width / width)
                var sum = 0L
                for (row in top until bottom) for (column in left until right) {
                    val pixel = picture.argb[row * picture.width + column]
                    sum += 299 * (pixel shr 16 and 255) + 587 * (pixel shr 8 and 255) + 114 * (pixel and 255)
                }
                out[y * width + x] = (sum / (1000L * (bottom - top) * (right - left))).toInt()
            }
        }
        return out
    }

    private companion object {
        const val SIZE = 480
        const val SMALLEST = 40
        const val LEVELS = 128
        /** The least change that counts, about four times that from pixel to pixel. */
        const val CLEAR = 56
        const val FAINT = 20
        /** The least length, of the longer side. */
        const val LONG = 0.07
        const val SHORT = 0.035
        const val SLANT = 0.4       // tan of about 22 degrees
        const val ALIKE = 0.97      // cos of about 14 degrees
        const val THICKEST = 1.0    // pixels
    }
}
