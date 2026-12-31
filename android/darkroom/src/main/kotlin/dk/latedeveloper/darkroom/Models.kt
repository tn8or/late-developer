package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.Balance
import dk.latedeveloper.rules.Box
import dk.latedeveloper.rules.Crop
import dk.latedeveloper.rules.Cropper
import dk.latedeveloper.rules.Depth
import dk.latedeveloper.rules.Level
import dk.latedeveloper.rules.Picture
import dk.latedeveloper.rules.Recipe
import dk.latedeveloper.rules.Renderer
import dk.latedeveloper.rules.Scene
import dk.latedeveloper.rules.Standouts
import dk.latedeveloper.rules.Style
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/** Something a model found, with its place from 0 to 1 of the photo. [kind] is a number in the COCO list. */
data class Thing(val kind: Int, val box: Box, val sureness: Double) {
    /** The others only tell where not to cut: a statue or a mascot is a little like something the model knows. */
    val isSure: Boolean get() = sureness >= 0.4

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

/** Reads people, animals and things out of YOLOX's answer, also those that are barely there. See [Thing.isSure]. */
object Yolox {
    const val SIZE = 416
    const val PADDING = 114
    private const val VALUES = 85
    private const val SURE_ENOUGH = 0.1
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

/** Depth Anything answers with how near each place is. The photo is stretched to its size. */
object DepthAnything {
    const val WIDTH = 686
    const val HEIGHT = 518
    private val mean = floatArrayOf(0.485f, 0.456f, 0.406f)
    private val spread = floatArrayOf(0.229f, 0.224f, 0.225f)

    /** All of the red, then the green and the blue. */
    fun question(picture: Picture): FloatArray {
        val small = picture.resized(WIDTH, HEIGHT).argb
        val out = FloatArray(small.size * 3)
        for (channel in 0..2) for (i in small.indices) {
            out[channel * small.size + i] = ((small[i] shr (16 - 8 * channel) and 255) / 255f - mean[channel]) / spread[channel]
        }
        return out
    }

    fun depth(answer: FloatArray): Depth? = Depth.of(WIDTH, HEIGHT, answer)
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
    private val animals = (14..23).toSet()
    private val subjects = (1..8).toSet() + animals
    /** What must never be cut, even when it's only barely there. 77 is a teddy bear. */
    private val figures = animals + Thing.PERSON + 77
    /** Worth looking for when they are small: planes, boats and animals, but not every parked car. */
    private val rare = setOf(4, 8) + animals
    private const val SMALLEST_SUBJECT = 0.05
    private const val SMALLEST_RARE = 0.003
    private const val SMALLEST_PERSON = 0.02
    private const val SURE = 0.6
    private const val AIR = 0.15 // of the photo, on each side

    /** How many metres long the big ones are, from bicycle to boat, and from horse to giraffe. Not bears: most of those are pets. */
    private val metres = mapOf(
        Thing.PERSON to 1.7, 1 to 1.7, 2 to 4.5, 3 to 2.1, 4 to 30.0, 5 to 10.0, 6 to 20.0, 7 to 7.0, 8 to 5.0,
        17 to 2.4, 18 to 1.3, 19 to 2.4, 20 to 5.0, 22 to 2.4, 23 to 4.0,
    )
    /** The rest, as in the rules for the extras. */
    private const val SMALL = 0.4

    /** Looks at the whole photo, and then closer at each corner for animals too small to be seen at first. */
    fun things(picture: Picture, look: (Picture) -> List<Thing>): List<Thing> {
        val found = look(picture).toMutableList()
        for (row in 0..1) for (column in 0..1) {
            val width = picture.width * 2 / 3
            val height = picture.height * 2 / 3
            val left = column * (picture.width - width)
            val top = row * (picture.height - height)
            val part = Picture(width, height, IntArray(width * height) { picture.argb[(top + it / width) * picture.width + left + it % width] })
            for (thing in look(part)) {
                val box = thing.box
                // Something cut off by the corner's inner edges is only a part.
                val isCut = (if (column == 0) box.right > 0.98 else box.x < 0.02) || (if (row == 0) box.bottom > 0.98 else box.y < 0.02)
                if (thing.kind !in rare || thing.sureness < SURE || isCut) continue
                val placed = Box(
                    (left + box.x * width) / picture.width, (top + box.y * height) / picture.height,
                    box.width * width / picture.width, box.height * height / picture.height,
                )
                if (found.none { it.isSure && it.kind in rare && sharedPart(it.box, placed) > 0.3 }) found += thing.copy(box = placed)
            }
        }
        return withoutDoubles(found)
    }

    /**
     * A rabbit, which the model doesn't know, is often a little like a cat, a dog and a bear at once. That is one animal,
     * and as sure as they are together. Doubles have rougher boxes, which mustn't get in the way.
     */
    private fun withoutDoubles(found: List<Thing>): List<Thing> {
        val (alive, others) = found.partition { it.kind in animals }
        // Each one goes with the surest it covers, so it only counts once.
        val groups = mutableListOf<MutableList<Thing>>()
        for (thing in alive.sortedByDescending { it.sureness }) {
            val group = groups.firstOrNull { sharedPart(it.first().box, thing.box) > 0.5 }
            if (group == null) groups += mutableListOf(thing) else group += thing
        }
        val kept = others + groups.map { group ->
            group.first().copy(sureness = min(1.0, group.groupBy { it.kind }.values.sumOf { kind -> kind.maxOf { it.sureness } }))
        }
        return kept.filter { thing -> thing.isSure || kept.none { it.isSure && sharedPart(it.box, thing.box) > 0.5 } }
    }

    /** Televisions, laptops and phones. */
    private val screens = setOf(62, 63, 67)
    /** A smaller screen may just be in the room. Chosen on few photos, see LATE-66. */
    private const val SMALLEST_SCREEN = 0.2

    /**
     * A photo of what is on a screen, taken to remember something. Better to miss one than to leave out a photo of someone,
     * so even a guess at a person or an animal outside the screen is enough to keep it.
     */
    fun isOfScreen(things: List<Thing>): Boolean {
        val screen = things.filter { it.kind in screens && it.isSure && it.box.area >= SMALLEST_SCREEN }.maxByOrNull { it.box.area }?.box ?: return false
        return things.none { it.kind in figures && !(it.box in screen) }
    }

    private operator fun Box.contains(other: Box) =
        other.x >= x - EDGE && other.y >= y - EDGE && other.right <= right + EDGE && other.bottom <= bottom + EDGE
    private const val EDGE = 0.02

    fun scene(picture: Picture, faces: List<Box>, things: List<Thing>): Scene {
        val people = things.filter { it.isSure && it.kind == Thing.PERSON }.map { it.box }
        // A face without a person is often a painting or a statue. It is never cut, but it isn't what to crop to. It may
        // also be someone whose body wasn't found, so then nothing is.
        val lone = faces.any { face -> people.none { it.overlaps(face) } }
        // People far away may only be passing a tower or an animal. They aren't what to crop to either.
        val near = people.any { it.area >= SMALLEST_PERSON }
        val group = when {
            near -> things.filter { it.isSure && (it.kind == Thing.PERSON || it.kind in animals) }
            lone -> emptyList()
            else -> group(things)
        }
        val subject = if (group.isEmpty()) null else around(group.map { it.box } + if (near) faces else emptyList())
        return Scene(
            picture.width.toDouble(), picture.height.toDouble(), Horizon.of(picture), subject, people, faces,
            upright = Level.of(picture), things = besides(if (people.isEmpty() && faces.isEmpty()) group else emptyList(), things),
            clutter = (things - group.toSet()).map { it.box } + Standouts.of(picture), metres = metres(group, subject, picture),
        )
    }

    /** About how many metres the subject spans, going by the largest in it. A herd is longer than each of the cows. */
    private fun metres(group: List<Thing>, subject: Box?, picture: Picture): Double? {
        val largest = group.maxByOrNull { it.box.area } ?: return null
        fun length(box: Box) = max(box.width * picture.width, box.height * picture.height)
        return (metres[largest.kind] ?: SMALL) * length(subject!!) / length(largest.box)
    }

    /** The figures, and the vehicles that are clearly seen, besides the subject. */
    private fun besides(group: List<Thing>, things: List<Thing>): List<Box> =
        (things - group.toSet()).filter { it.kind in figures && !(it.isSure && it.kind == Thing.PERSON) || it.isSure && it.kind in subjects }.map { it.box }

    /** The subject and the things in a photo that leans, once it is turned level. Null if the subject isn't found again. */
    fun turned(picture: Picture, scene: Scene, look: (Picture) -> List<Thing>): Scene? {
        val lean = Cropper.lean(scene)
        if (lean == 0.0 || scene.subject == null || scene.people.isNotEmpty() || scene.faces.isNotEmpty()) return null
        val level = Renderer(picture, Recipe(balance = Balance.none, style = asItIs, crop = Crop(0.0, 0.0, 1.0, 1.0, -lean))).picture()
        val things = things(level) { if (it === level) withAir(it, look) else look(it) }
        val group = group(things)
        val subject = if (group.isEmpty()) return null else around(group.map { it.box })
        if (subject.area < scene.subject!!.area / 2) return null
        // In a flock, the rules must know where each one is, and not only how far they all go.
        return scene.copy(subject = subject, things = besides(group, things) + if (group.size > 1) group.map { it.box } else emptyList())
    }

    /**
     * The model is unsure how far something goes when it nearly fills the photo, and small changes to the photo then move
     * the box by several percent. With grey all around, it holds still.
     */
    private fun withAir(picture: Picture, look: (Picture) -> List<Thing>): List<Thing> {
        val left = (picture.width * AIR).toInt()
        val top = (picture.height * AIR).toInt()
        val width = picture.width + 2 * left
        val height = picture.height + 2 * top
        val grey = 0xFF shl 24 or (Yolox.PADDING * 0x010101)
        val larger = Picture(width, height, IntArray(width * height) { grey })
        for (y in 0 until picture.height) picture.argb.copyInto(larger.argb, (top + y) * width + left, y * picture.width, (y + 1) * picture.width)
        return look(larger).mapNotNull { thing ->
            val box = thing.box
            val x = ((box.x * width - left) / picture.width).coerceIn(0.0, 1.0)
            val y = ((box.y * height - top) / picture.height).coerceIn(0.0, 1.0)
            val right = ((box.right * width - left) / picture.width).coerceIn(0.0, 1.0)
            val bottom = ((box.bottom * height - top) / picture.height).coerceIn(0.0, 1.0)
            if (right > x && bottom > y) thing.copy(box = Box(x, y, right - x, bottom - y)) else null
        }
    }

    /** Every animal, if one of them is large enough. Otherwise the largest vehicle, with others of its kind nearly as large. */
    private fun group(things: List<Thing>): List<Thing> {
        val sure = things.filter { it.isSure && it.kind in subjects }
        val worthy = sure.filter { it.box.area >= SMALLEST_SUBJECT || it.kind in rare && it.sureness >= SURE && it.box.area >= SMALLEST_RARE }
        if (worthy.any { it.kind in animals }) return sure.filter { it.kind in animals }
        val largest = worthy.maxByOrNull { it.box.area } ?: return emptyList()
        return sure.filter { it.kind == largest.kind && it.box.area >= largest.box.area / 3 }
    }

    private val asItIs = Style("", listOf(0.0, 0.25, 0.5, 0.75, 1.0), saturation = 1.0, warmth = 0.0)

    private fun around(boxes: List<Box>): Box {
        val left = boxes.minOf { it.x }
        val top = boxes.minOf { it.y }
        return Box(left, top, boxes.maxOf { it.right } - left, boxes.maxOf { it.bottom } - top)
    }
}
