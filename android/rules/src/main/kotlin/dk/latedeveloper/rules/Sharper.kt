package dk.latedeveloper.rules

import kotlin.math.abs

/**
 * Live Photos and Motion Photos hold a short video. When the photo is shaken, one of its frames can be the better picture.
 * Nothing is guessed, but a frame has fewer pixels and shows another moment.
 */
object Sharper {
    data class Frame(
        /** Seconds from the photo, below zero before it. */
        val fromPhoto: Double,
        /** See [Shaken]. */
        val shaken: Double,
        /** A difference hash, as in [PhotoFacts]. */
        val look: ULong?,
        val faces: Faces,
    )

    /** The video sees a little less than the photo, so it can cut off a head that the photo has all of. */
    data class Faces(val all: Int, val whole: Int) {
        /** Whether everyone in [other] is here too, with their whole head if it was there. */
        fun hasAll(other: Faces): Boolean = all >= other.all && whole >= other.whole

        companion object {
            private val PICTURE = Box(0.0, 0.0, 1.0, 1.0)

            /** [boxes] are parts of the picture, as in [Scene]. */
            fun of(boxes: List<Box>) = Faces(
                boxes.size,
                // A found face ends at the forehead, and the ears stick out.
                boxes.count { PICTURE.contains(Box(it.x - it.width * 0.1, it.y - it.height * 0.3, it.width * 1.2, it.height * 1.3)) },
            )
        }
    }

    /** How much better a frame has to be. The photo has more pixels, and is the moment that was chosen. */
    private const val PHOTO_IS_WORTH = 1.4
    /** With more bits apart, the phone was on its way up or down. */
    private const val MOST_BITS_APART = 20

    /** Whether it is worth opening the video. No frame can beat a photo that is sharper than this. */
    fun isWorthSeeking(shaken: Double): Boolean = PHOTO_IS_WORTH * (1 - shaken) < 1

    /** The place in [frames] of the one to use, or null to stay with the [photo]. Nobody in the photo may be missing from it. */
    fun choose(photo: Frame, frames: List<Frame>): Int? {
        var best: Int? = null
        var most = PHOTO_IS_WORTH * (1 - photo.shaken)
        frames.forEachIndexed { place, frame ->
            if (frame.look == null || photo.look == null || (frame.look xor photo.look).countOneBits() > MOST_BITS_APART) return@forEachIndexed
            if (!frame.faces.hasAll(photo.faces)) return@forEachIndexed
            // A frame that would need a better one itself is no better picture.
            if (isWorthSeeking(frame.shaken)) return@forEachIndexed
            val worth = (1 - frame.shaken) * (1 - abs(frame.fromPhoto) / 10)
            if (worth > most) { best = place; most = worth }
        }
        return best
    }
}
