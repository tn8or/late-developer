package dk.latedeveloper.darkroom

/** Where the short video is in the file of a Motion Photo. Google's format, its older one, and Samsung's own. */
class MotionPhoto(val start: Int, val length: Int, /** Seconds into the video, if the file says when the photo was taken. */ val photoAt: Double?) {
    companion object {
        private const val SAMSUNG = "MotionPhoto_Data"

        /** Null for an ordinary photo. [xmp] is what the file says about itself. */
        fun find(file: ByteArray, xmp: String?): MotionPhoto? {
            val start = fromEnd(xmp.orEmpty())?.let { file.size - it }?.takeIf { isVideo(file, it) }?.toInt()
                ?: afterMark(file) ?: return null
            val time = number(xmp.orEmpty(), "MotionPhotoPresentationTimestampUs") ?: number(xmp.orEmpty(), "MicroVideoPresentationTimestampUs")
            return MotionPhoto(start, file.size - start, time?.takeIf { it >= 0 }?.let { it / 1e6 })
        }

        /** How many bytes from the end of the file the video begins. */
        private fun fromEnd(xmp: String): Long? {
            // The parts lie one after another at the end of the file, in this order.
            val parts = Regex("""<Container:Item\b[^>]*>""").findAll(xmp).map { it.value }.toList()
            val video = parts.indexOfFirst { Regex("""Item:Semantic\s*=\s*["']MotionPhoto["']""").containsMatchIn(it) }
            if (video >= 0) return parts.drop(video).sumOf { number(it, "Item:Length") ?: 0 }
            return number(xmp, "MicroVideoOffset")
        }

        private fun number(text: String, name: String): Long? =
            Regex("""$name\s*=\s*["'](-?\d+)["']""").find(text)?.groupValues?.get(1)?.toLongOrNull()

        /** A video file has "ftyp" after its first four bytes. */
        private fun isVideo(file: ByteArray, start: Long) = start in 1..file.size - 8L && isAt(file, start.toInt() + 4, "ftyp")

        private fun afterMark(file: ByteArray): Int? =
            (1..file.size - SAMSUNG.length).firstOrNull { file[it] == 'M'.code.toByte() && isAt(file, it, SAMSUNG) && isVideo(file, it + SAMSUNG.length.toLong()) }
                ?.let { it + SAMSUNG.length }

        private fun isAt(file: ByteArray, place: Int, text: String) =
            place + text.length <= file.size && text.indices.all { file[place + it] == text[it].code.toByte() }
    }
}
