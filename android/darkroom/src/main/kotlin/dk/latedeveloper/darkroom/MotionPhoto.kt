package dk.latedeveloper.darkroom

import kotlin.math.roundToLong

/**
 * Where the short video is in the file of a Motion Photo. Google's format, its older one, and Samsung's own.
 * Google's is described at https://developer.android.com/media/platform/motion-photo-format
 */
class MotionPhoto(val start: Int, val length: Int, /** Seconds into the video, if the file says when the photo was taken. */ val photoAt: Double?) {
    companion object {
        private const val SAMSUNG = "MotionPhoto_Data"
        private const val NOTE = "http://ns.adobe.com/xap/1.0/\u0000"

        /** Null for an ordinary photo. [xmp] is what the file says about itself. */
        fun find(file: ByteArray, xmp: String?): MotionPhoto? {
            val start = fromEnd(xmp.orEmpty())?.let { file.size - it }?.takeIf { isVideo(file, it) }?.toInt()
                ?: afterMark(file) ?: return null
            val time = number(xmp.orEmpty(), "MotionPhotoPresentationTimestampUs") ?: number(xmp.orEmpty(), "MicroVideoPresentationTimestampUs")
            return MotionPhoto(start, file.size - start, time?.takeIf { it >= 0 }?.let { it / 1e6 })
        }

        /** Puts [video] behind the JPEG file [photo], and a note in the photo of where it is and when in it the photo was taken. */
        fun join(photo: ByteArray, video: ByteArray, photoAt: Double?): ByteArray {
            var place = 2
            var noteAt: Int? = null
            var old: IntRange? = null
            // The parts before the picture itself: a mark of two bytes, the length in two, and the content.
            while (place + 4 <= photo.size && photo[place] == 0xFF.toByte() && photo[place + 1] != 0xDA.toByte()) {
                val end = place + 2 + ((photo[place + 2].toInt() and 255) shl 8 or (photo[place + 3].toInt() and 255))
                val kind = photo[place + 1].toInt() and 255
                if (old == null && kind == 0xE1 && isAt(photo, place + 4, NOTE)) old = place until end
                // Right after what must come first: the plain header and the camera's details.
                else if (noteAt == null && kind != 0xE0 && !(kind == 0xE1 && isAt(photo, place + 4, "Exif"))) noteAt = place
                place = end
            }
            val before = old?.let { photo.copyOfRange(it.first + 4 + NOTE.length, it.last + 1).decodeToString() }
            val note = NOTE.toByteArray() + xmp(before, video.size, photoAt).toByteArray()
            val length = note.size + 2
            val part = byteArrayOf(0xFF.toByte(), 0xE1.toByte(), (length shr 8).toByte(), length.toByte()) + note
            val at = minOf(noteAt ?: place, old?.first ?: place)
            return photo.copyOfRange(0, at) + part +
                (if (old == null) photo.copyOfRange(at, photo.size) else photo.copyOfRange(at, old.first) + photo.copyOfRange(old.last + 1, photo.size)) + video
        }

        /** The note, with what the photo already says about its HDR layer. */
        private fun xmp(before: String?, length: Int, photoAt: Double?): String {
            val camera = """xmlns:GCamera="http://ns.google.com/photos/1.0/camera/" GCamera:MotionPhoto="1" GCamera:MotionPhotoVersion="1" """ +
                """GCamera:MotionPhotoPresentationTimestampUs="${photoAt?.let { (it * 1e6).roundToLong() } ?: -1}""""
            val item = """<rdf:li rdf:parseType="Resource"><Container:Item Item:Mime="video/mp4" Item:Semantic="MotionPhoto" Item:Length="$length"/></rdf:li>"""
            val start = "<rdf:Description"
            val end = "</rdf:Seq>"
            val about = before?.takeIf { "<Container:Item" in it && start in it && end in it } ?: """
                <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"><rdf:Description rdf:about=""
                xmlns:Container="http://ns.google.com/photos/1.0/container/" xmlns:Item="http://ns.google.com/photos/1.0/container/item/"><Container:Directory><rdf:Seq>
                <rdf:li rdf:parseType="Resource"><Container:Item Item:Mime="image/jpeg" Item:Semantic="Primary"/></rdf:li>
                </rdf:Seq></Container:Directory></rdf:Description></rdf:RDF></x:xmpmeta>""".trimIndent()
            return about.replaceFirst(start, "$start $camera").replaceFirst(end, item + end)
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
