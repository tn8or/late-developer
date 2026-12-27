package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.Box
import dk.latedeveloper.rules.Picture
import dk.latedeveloper.rules.Scene
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/** Something a model found, with its place from 0 to 1 of the photo. [kind] is a number in the COCO list. */
data class Thing(val kind: Int, val box: Box, val sureness: Double) {
    companion object {
        const val PERSON = 0
    }
}

/** A photo made to fit a model's square input. It sits at the top left, and the rest is [padding]. */
class Letterbox private constructor(val square: Picture, private val usedWidth: Int, internal val usedHeight: Int) {
    /** From the middle and the size in the square to a box in the photo, or null if nothing of it is in there. */
    internal fun box(x: Double, y: Double, width: Double, height: Double): Box? {
        val left = ((x - width / 2) / usedWidth).coerceIn(0.0, 1.0)
        val top = ((y - height / 2) / usedHeight).coerceIn(0.0, 1.0)
        val right = ((x + width / 2) / usedWidth).coerceIn(0.0, 1.0)
        val bottom = ((y + height / 2) / usedHeight).coerceIn(0.0, 1.0)
        return if (right > left && bottom > top) Box(left, top, right - left, bottom - top) else null
    }

    companion object {
        fun fit(picture: Picture, size: Int, padding: Int): Letterbox {
            val scale = size.toDouble() / max(picture.width, picture.height)
            val width = (picture.width * scale).toInt().coerceIn(1, size)
            val height = (picture.height * scale).toInt().coerceIn(1, size)
            val small = picture.resized(width, height)
            val argb = IntArray(size * size) { (255 shl 24) or (padding shl 16) or (padding shl 8) or padding }
            for (y in 0 until height) small.argb.copyInto(argb, y * size, y * width, (y + 1) * width)
            return Letterbox(Picture(size, size, argb), width, height)
        }
    }
}

/** Averages when it shrinks, so small faces don't fall between the pixels. */
fun Picture.resized(newWidth: Int, newHeight: Int): Picture {
    if (newWidth == width && newHeight == height) return this
    val out = IntArray(newWidth * newHeight)
    for (y in 0 until newHeight) {
        val top = (y.toLong() * height / newHeight).toInt()
        val bottom = max(top + 1, ((y + 1L) * height / newHeight).toInt())
        for (x in 0 until newWidth) {
            val left = (x.toLong() * width / newWidth).toInt()
            val right = max(left + 1, ((x + 1L) * width / newWidth).toInt())
            var red = 0L
            var green = 0L
            var blue = 0L
            for (row in top until bottom) for (column in left until right) {
                val pixel = argb[row * width + column]
                red += pixel shr 16 and 255
                green += pixel shr 8 and 255
                blue += pixel and 255
            }
            val n = (bottom - top) * (right - left)
            out[y * newWidth + x] = (255 shl 24) or ((red / n).toInt() shl 16) or ((green / n).toInt() shl 8) or (blue / n).toInt()
        }
    }
    return Picture(newWidth, newHeight, out)
}

/** Reads faces out of YuNet's answer: three grids, each with sureness (twice), box and landmarks. */
object YuNet {
    const val SIZE = 640
    private val strides = listOf(8, 16, 32)
    private const val SURE_ENOUGH = 0.6

    /** The lengths of the twelve answers, in order. */
    val outputSizes: List<Int> = listOf(1, 1, 4, 10).flatMap { values -> strides.map { (SIZE / it) * (SIZE / it) * values } }

    fun faces(outputs: List<FloatArray>, photo: Letterbox): List<Box> {
        require(outputs.map { it.size } == outputSizes) { "YuNet answered with ${outputs.map { it.size }}" }
        val found = mutableListOf<Thing>()
        for ((grid, stride) in strides.withIndex()) {
            val columns = SIZE / stride
            val boxes = outputs[6 + grid]
            for (cell in 0 until columns * columns) {
                val sureness = sqrt(outputs[grid][cell].coerceIn(0f, 1f).toDouble() * outputs[3 + grid][cell].coerceIn(0f, 1f))
                if (sureness < SURE_ENOUGH) continue
                val box = photo.box(
                    (cell % columns + boxes[cell * 4].toDouble()) * stride, (cell / columns + boxes[cell * 4 + 1].toDouble()) * stride,
                    exp(boxes[cell * 4 + 2].toDouble()) * stride, exp(boxes[cell * 4 + 3].toDouble()) * stride,
                ) ?: continue
                found += Thing(Thing.PERSON, box, sureness)
            }
        }
        return withoutOverlaps(found).map { it.box }
    }
}

/** Reads people, animals and things out of YOLOX's answer. */
object Yolox {
    const val SIZE = 416
    const val PADDING = 114
    private const val VALUES = 85
    private const val SURE_ENOUGH = 0.4
    val outputSize = listOf(8, 16, 32).sumOf { (SIZE / it) * (SIZE / it) } * VALUES

    fun things(output: FloatArray, photo: Letterbox): List<Thing> {
        require(output.size == outputSize) { "YOLOX answered with ${output.size} numbers" }
        val found = mutableListOf<Thing>()
        var at = 0
        for (stride in listOf(8, 16, 32)) for (row in 0 until SIZE / stride) for (column in 0 until SIZE / stride) {
            val start = at
            at += VALUES
            if (output[start + 4] < SURE_ENOUGH) continue
            val kind = (0 until VALUES - 5).maxBy { output[start + 5 + it] }
            val sureness = output[start + 4].toDouble() * output[start + 5 + kind]
            if (sureness < SURE_ENOUGH) continue
            val box = photo.box(
                (column + output[start].toDouble()) * stride, (row + output[start + 1].toDouble()) * stride,
                exp(output[start + 2].toDouble()) * stride, exp(output[start + 3].toDouble()) * stride,
            ) ?: continue
            found += Thing(kind, box, sureness)
        }
        return found.groupBy { it.kind }.values.flatMap(::withoutOverlaps).sortedByDescending { it.sureness }
    }
}

/** NIMA answers with how likely each mark from 1 to 10 is. */
object Nima {
    const val SIZE = 224
    fun score(marks: FloatArray): Double = marks.withIndex().sumOf { (i, share) -> (i + 1.0) * share }
}

/** The surest of each bunch of boxes that cover the same thing. */
private fun withoutOverlaps(found: List<Thing>): List<Thing> {
    val kept = mutableListOf<Thing>()
    for (thing in found.sortedByDescending { it.sureness }) if (kept.none { sharedPart(it.box, thing.box) > 0.45 }) kept += thing
    return kept
}

private fun sharedPart(a: Box, b: Box): Double {
    val shared = max(0.0, min(a.right, b.right) - max(a.x, b.x)) * max(0.0, min(a.bottom, b.bottom) - max(a.y, b.y))
    return shared / (a.area + b.area - shared)
}

/** Puts what the models found together for the rules. */
object Seeing {
    /** Animals and what people travel in. The rest of the COCO list is mostly furniture and lunch. */
    private val subjects = (1..8).toSet() + (14..23)
    private const val SMALLEST_SUBJECT = 0.01

    /** Televisions, laptops and phones. */
    private val screens = setOf(62, 63, 67)
    private const val MOST_OF_THE_PHOTO = 0.5
    private const val SURELY_A_SCREEN = 0.4

    /** A photo of what is on a screen, taken to remember something. Better to miss one than to leave out a photo of someone. */
    fun isOfScreen(things: List<Thing>): Boolean {
        val screen = things.filter { it.kind in screens && it.sureness >= SURELY_A_SCREEN && it.box.area >= MOST_OF_THE_PHOTO }.maxByOrNull { it.box.area }?.box ?: return false
        return things.none { it.kind == Thing.PERSON && !(it.box in screen) }
    }

    private operator fun Box.contains(other: Box) =
        other.x >= x - EDGE && other.y >= y - EDGE && other.right <= right + EDGE && other.bottom <= bottom + EDGE
    private const val EDGE = 0.02

    fun scene(picture: Picture, faces: List<Box>, things: List<Thing>): Scene {
        val people = things.filter { it.kind == Thing.PERSON }.map { it.box }
        val subject = if (people.isNotEmpty() || faces.isNotEmpty()) around(people + faces)
        else things.filter { it.kind in subjects && it.box.area >= SMALLEST_SUBJECT }.maxByOrNull { it.box.area }?.box
        return Scene(picture.width.toDouble(), picture.height.toDouble(), Horizon.of(picture), subject, people, faces)
    }

    private fun around(boxes: List<Box>): Box {
        val left = boxes.minOf { it.x }
        val top = boxes.minOf { it.y }
        return Box(left, top, boxes.maxOf { it.right } - left, boxes.maxOf { it.bottom } - top)
    }
}
