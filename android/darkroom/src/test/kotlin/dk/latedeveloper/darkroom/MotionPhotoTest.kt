package dk.latedeveloper.darkroom

import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class MotionPhotoTest {
    private val photo = ByteArray(500) { 7 }
    private val video = byteArrayOf(0, 0, 0, 24) + "ftypmp42".toByteArray() + ByteArray(88)

    private fun xmp(vararg parts: Pair<String, Int>, time: Long = 1_250_000) = """
        <rdf:Description GCamera:MotionPhoto="1" GCamera:MotionPhotoPresentationTimestampUs="$time"><Container:Directory><rdf:Seq>
        ${parts.joinToString("\n") { (name, length) -> """<rdf:li rdf:parseType="Resource"><Container:Item Item:Mime="x/y" Item:Semantic="$name" Item:Length="$length"/></rdf:li>""" }}
        </rdf:Seq></Container:Directory></rdf:Description>"""

    @Test fun `the video is at the end`() {
        val found = MotionPhoto.find(photo + ByteArray(40) + video, xmp("Primary" to 0, "GainMap" to 40, "MotionPhoto" to 100))!!
        assertEquals(540 to 100, found.start to found.length)
        assertEquals(1.25, found.photoAt)
    }

    @Test fun `something may come after it, and the time may be unknown`() {
        val found = MotionPhoto.find(photo + video + ByteArray(30), xmp("Primary" to 0, "MotionPhoto" to 100, "Other" to 30, time = -1))!!
        assertEquals(500, found.start)
        assertNull(found.photoAt)
    }

    @Test fun `the older kind`() =
        assertEquals(500, MotionPhoto.find(photo + video, """<x GCamera:MicroVideo="1" GCamera:MicroVideoOffset="100"/>""")!!.start)

    @Test fun `Samsung's own mark, also when the numbers are wrong`() {
        val file = photo + "MotionPhoto_Data".toByteArray() + video
        assertEquals(516, MotionPhoto.find(file, null)!!.start)
        assertEquals(516, MotionPhoto.find(file, xmp("MotionPhoto" to 90))!!.start)
    }

    private fun part(mark: Int, content: String) =
        byteArrayOf(-1, mark.toByte(), ((content.length + 2) shr 8).toByte(), (content.length + 2).toByte()) + content.toByteArray(Charsets.ISO_8859_1)

    private fun note(file: ByteArray): String {
        val text = file.toString(Charsets.ISO_8859_1)
        assertEquals(1, Regex("http://ns.adobe.com/xap/1.0/\u0000").findAll(text).count())
        return text.substringAfter("xap/1.0/\u0000").substringBefore("</x:xmpmeta>")
    }

    private val start = byteArrayOf(-1, 0xD8.toByte())
    private val rest = part(0xE2, "MPF") + part(0xDB, "table") + part(0xDA, "") + ByteArray(50) { 9 } + byteArrayOf(-1, 0xD9.toByte())

    @Test fun `a video is put behind a photo`() {
        val details = part(0xE0, "JFIF") + part(0xE1, "Exif\u0000\u0000details")
        val joined = MotionPhoto.join(start + details + rest, video, 0.75)
        val found = MotionPhoto.find(joined, note(joined))!!
        assertEquals(joined.size - 100 to 100, found.start to found.length)
        assertEquals(0.75, found.photoAt)
        assertContentEquals(video, joined.copyOfRange(found.start, joined.size))
        assertContentEquals(start + details, joined.copyOf(2 + details.size), "the camera's details stay first")
        assertContentEquals(rest, joined.copyOfRange(found.start - rest.size, found.start), "the picture is untouched")
        val length = (joined[2 + details.size + 2].toInt() and 255 shl 8) + (joined[2 + details.size + 3].toInt() and 255)
        assertEquals(found.start - rest.size, 2 + details.size + 2 + length)
        assertNull(MotionPhoto.join(start + rest, video, null).let { MotionPhoto.find(it, note(it)) }!!.photoAt)
    }

    @Test fun `what the photo says about its HDR layer is kept`() {
        val before = """<x:xmpmeta><rdf:RDF><rdf:Description xmlns:hdrgm="x" hdrgm:Version="1.0"><Container:Directory><rdf:Seq>
            <rdf:li rdf:parseType="Resource"><Container:Item Item:Semantic="Primary" Item:Mime="image/jpeg"/></rdf:li>
            <rdf:li rdf:parseType="Resource"><Container:Item Item:Semantic="GainMap" Item:Mime="image/jpeg" Item:Length="40"/></rdf:li>
            </rdf:Seq></Container:Directory></rdf:Description></rdf:RDF></x:xmpmeta>"""
        val joined = MotionPhoto.join(start + part(0xE1, "http://ns.adobe.com/xap/1.0/\u0000$before") + rest + ByteArray(40), video, 0.75)
        val after = note(joined)
        assertTrue("hdrgm:Version=\"1.0\"" in after)
        assertEquals(listOf("Primary", "GainMap", "MotionPhoto"), Regex("Item:Semantic=\"(\\w+)\"").findAll(after).map { it.groupValues[1] }.toList())
        assertEquals(joined.size - 100, MotionPhoto.find(joined, after)!!.start)
    }

    @Test fun `an ordinary photo has none`() {
        assertNull(MotionPhoto.find(photo, null))
        assertNull(MotionPhoto.find(photo, xmp("Primary" to 0, "MotionPhoto" to 100)))
        assertNull(MotionPhoto.find(photo, xmp("MotionPhoto" to 9_999)))
        assertNull(MotionPhoto.find(ByteArray(3), null))
    }
}
