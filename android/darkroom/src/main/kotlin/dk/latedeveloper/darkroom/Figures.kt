package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.Box
import dk.latedeveloper.rules.Picture
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** Which of the faces and animals that were found can be told from others of their kind. */
object Figures {
    /** Pixels, in the picture that is looked at. Smaller ones have too little left to tell them apart by. */
    private const val SMALLEST_FACE = 40
    private const val SMALLEST_ANIMAL = 100

    /** Places in [faces]. A dog's face can look like a person's, so one in an animal with no person around it is left out. */
    fun people(picture: Picture, faces: List<Box>, things: List<Thing>): List<Int> {
        val sure = things.filter { it.isSure }
        return faces.indices.filter { i ->
            val face = faces[i]
            val holders = sure.filter { inside(face, it.box) > 0.8 }
            face.width * picture.width >= SMALLEST_FACE && (holders.none(::isAnimal) || holders.any { it.kind == Thing.PERSON })
        }
    }

    fun animals(picture: Picture, things: List<Thing>): List<Box> = things.filter { it.isSure && isAnimal(it) }.map { it.box }
        .filter { min(it.width * picture.width, it.height * picture.height) >= SMALLEST_ANIMAL }

    /** From bird to giraffe in the COCO list. */
    private fun isAnimal(thing: Thing) = thing.kind in 14..23

    /** How much of [part] is in [whole]. */
    private fun inside(part: Box, whole: Box): Double {
        val width = min(part.right, whole.right) - max(part.x, whole.x)
        val height = min(part.bottom, whole.bottom) - max(part.y, whole.y)
        return if (width <= 0 || height <= 0) 0.0 else width * height / part.area
    }
}

/** What an animal model answers with is as long as [LENGTH], for a picture stretched to its size. */
object AnimalLook {
    const val SIZE = 224
    const val LENGTH = 384

    fun question(picture: Picture, box: Box): Picture = picture.part(box).resized(SIZE, SIZE)
}

/** A square around [box] with a little air, moved in from the edges. */
internal fun Picture.portrait(box: Box): Picture {
    val side = (maxOf(box.width * width, box.height * height) * 1.3).coerceAtMost(minOf(width, height).toDouble())
    val left = ((box.x + box.width / 2) * width - side / 2).coerceIn(0.0, width - side)
    val top = ((box.y + box.height / 2) * height - side / 2).coerceIn(0.0, height - side)
    return part(Box(left / width, top / height, side / width, side / height))
}

/** Only what is in [box]. */
internal fun Picture.part(box: Box): Picture {
    val left = (box.x * width).roundToInt().coerceIn(0, width - 1)
    val top = (box.y * height).roundToInt().coerceIn(0, height - 1)
    val wide = (box.width * width).roundToInt().coerceIn(1, width - left)
    val high = (box.height * height).roundToInt().coerceIn(1, height - top)
    return Picture(wide, high, IntArray(wide * high) { argb[(top + it / wide) * width + left + it % wide] })
}
