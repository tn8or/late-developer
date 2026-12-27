package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.Box
import dk.latedeveloper.rules.Picture
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.sqrt

/** A place in a picture, in pixels. */
data class Spot(val x: Double, val y: Double)

/** Where the eyes, the nose and the corners of the mouth are. Only needed to tell people apart. */
object Landmarks {
    /** For each of [faces], which came from the same answer: the eye, eye, nose, mouth, mouth as YuNet orders them. Null if it can't be found again. */
    fun of(faces: List<Box>, outputs: List<FloatArray>, picture: Picture, fitted: Letterbox): List<List<Spot>?> {
        val found = arrayOfNulls<List<Spot>>(faces.size)
        // How much of the photo one pixel in the square covers.
        val pixel = fitted.box(0.5, 0.5, 1.0, 1.0)!!
        val scaleX = picture.width * pixel.width
        val scaleY = picture.height * pixel.height
        for ((grid, stride) in listOf(8, 16, 32).withIndex()) {
            val columns = YuNet.SIZE / stride
            val boxes = outputs[6 + grid]
            val points = outputs[9 + grid]
            for (cell in 0 until columns * columns) {
                if (outputs[grid][cell] * outputs[3 + grid][cell] < SURE_ENOUGH) continue
                val column = cell % columns
                val row = cell / columns
                val box = fitted.box(
                    (column + boxes[cell * 4].toDouble()) * stride, (row + boxes[cell * 4 + 1].toDouble()) * stride,
                    exp(boxes[cell * 4 + 2].toDouble()) * stride, exp(boxes[cell * 4 + 3].toDouble()) * stride,
                )
                val face = faces.indexOf(box)
                if (face < 0) continue
                found[face] = List(5) {
                    Spot((column + points[cell * 10 + it * 2]) * stride * scaleX, (row + points[cell * 10 + it * 2 + 1]) * stride * scaleY)
                }
            }
        }
        return found.toList()
    }

    /** Lower than what YuNet needs to call it a face, so none of those is missed. */
    private const val SURE_ENOUGH = 0.3
}

/** Turns a face upright and to the size SFace was trained on, so that only the face differs from one photo to the next. */
object UprightFace {
    const val SIZE = 112

    /** Where SFace wants the five places to be. */
    internal val wanted = listOf(Spot(38.2946, 51.6963), Spot(73.5318, 51.5014), Spot(56.0252, 71.7366), Spot(41.5493, 92.3655), Spot(70.7299, 92.2041))

    fun of(picture: Picture, landmarks: List<Spot>): Picture {
        // Fitted from the photo to the wanted places and then turned around, as SFace was trained.
        val place = Placement.between(landmarks, wanted).reversed()
        return Picture(SIZE, SIZE, IntArray(SIZE * SIZE) { i ->
            val spot = place.of(Spot((i % SIZE).toDouble(), (i / SIZE).toDouble()))
            picture.between(spot.x, spot.y)
        })
    }

    /** Between four pixels, and black outside the picture. */
    private fun Picture.between(x: Double, y: Double): Int {
        val left = floor(x).toInt()
        val top = floor(y).toInt()
        val across = x - left
        val down = y - top
        var red = 0.0
        var green = 0.0
        var blue = 0.0
        for (dy in 0..1) for (dx in 0..1) {
            val column = left + dx
            val row = top + dy
            if (column !in 0 until width || row !in 0 until height) continue
            val part = (if (dx == 0) 1 - across else across) * (if (dy == 0) 1 - down else down)
            val pixel = argb[row * width + column]
            red += part * (pixel shr 16 and 255)
            green += part * (pixel shr 8 and 255)
            blue += part * (pixel and 255)
        }
        return (255 shl 24) or ((red + 0.5).toInt() shl 16) or ((green + 0.5).toInt() shl 8) or (blue + 0.5).toInt()
    }
}

/** Turns, scales and moves, but never stretches or mirrors. */
internal class Placement private constructor(private val a: Double, private val b: Double, private val x: Double, private val y: Double) {
    fun of(spot: Spot) = Spot(a * spot.x - b * spot.y + x, b * spot.x + a * spot.y + y)

    fun reversed(): Placement {
        val size = a * a + b * b
        return Placement(a / size, -b / size, -(a * x + b * y) / size, (b * x - a * y) / size)
    }

    val scale: Double get() = sqrt(a * a + b * b)

    companion object {
        /** The one that brings [from] closest to [to], by least squares. */
        fun between(from: List<Spot>, to: List<Spot>): Placement {
            require(from.size == to.size && from.size >= 2)
            val fromX = from.sumOf { it.x } / from.size
            val fromY = from.sumOf { it.y } / from.size
            val toX = to.sumOf { it.x } / to.size
            val toY = to.sumOf { it.y } / to.size
            var along = 0.0
            var across = 0.0
            var size = 0.0
            for ((p, q) in from zip to) {
                val px = p.x - fromX
                val py = p.y - fromY
                along += px * (q.x - toX) + py * (q.y - toY)
                across += px * (q.y - toY) - py * (q.x - toX)
                size += px * px + py * py
            }
            val a = along / size
            val b = across / size
            return Placement(a, b, toX - a * fromX + b * fromY, toY - b * fromX - a * fromY)
        }
    }
}
