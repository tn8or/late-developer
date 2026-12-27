package dk.latedeveloper.darkroom

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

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

    @Test fun `an ordinary photo has none`() {
        assertNull(MotionPhoto.find(photo, null))
        assertNull(MotionPhoto.find(photo, xmp("Primary" to 0, "MotionPhoto" to 100)))
        assertNull(MotionPhoto.find(photo, xmp("MotionPhoto" to 9_999)))
        assertNull(MotionPhoto.find(ByteArray(3), null))
    }
}
