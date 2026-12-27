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
        val faces: Int,
    )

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
            if (frame.faces < photo.faces) return@forEachIndexed
            // A frame that would need a better one itself is no better picture.
            if (isWorthSeeking(frame.shaken)) return@forEachIndexed
            val worth = (1 - frame.shaken) * (1 - abs(frame.fromPhoto) / 10)
            if (worth > most) { best = place; most = worth }
        }
        return best
    }
}
