package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.Picture
import kotlin.math.ln
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class FaceLookTest {
    private fun picture(width: Int, height: Int, colour: (Int, Int) -> Int) =
        Picture(width, height, IntArray(width * height) { (255 shl 24) or colour(it % width, it / width) })

    private fun near(expected: Spot, actual: Spot, within: Double = 0.001) {
        assertEquals(expected.x, actual.x, within)
        assertEquals(expected.y, actual.y, within)
    }

    @Test fun `finds how a face is turned, sized and placed`() {
        // A quarter turn, twice as large, and moved.
        val turned = UprightFace.wanted.map { Spot(-2 * it.y + 500, 2 * it.x + 30) }
        val place = Placement.between(UprightFace.wanted, turned)
        assertEquals(2.0, place.scale, 1e-9)
        UprightFace.wanted.zip(turned).forEach { (from, to) ->
            near(to, place.of(from))
            near(from, place.reversed().of(to))
        }
    }

    @Test fun `a face that is already right stays as it is`() {
        val photo = picture(112, 112) { x, y -> (x shl 16) or (y shl 8) or (x xor y) }
        assertEquals(photo.argb.toList(), UprightFace.of(photo, UprightFace.wanted).argb.toList())
    }

    @Test fun `a face upside down is turned up again`() {
        val upright = picture(112, 112) { x, y -> (x shl 16) or (y shl 8) }
        val flipped = picture(112, 112) { x, y -> ((111 - x) shl 16) or ((111 - y) shl 8) }
        val result = UprightFace.of(flipped, UprightFace.wanted.map { Spot(111 - it.x, 111 - it.y) })
        assertEquals(upright.argb.toList(), result.argb.toList())
    }

    @Test fun `outside the photo it is black`() {
        val photo = picture(112, 112) { _, _ -> 0xFFFFFF }
        val result = UprightFace.of(photo, UprightFace.wanted.map { Spot(it.x - 56, it.y) })
        assertEquals(0xFF000000.toInt(), result.argb[50 * 112])
        assertEquals(-1, result.argb[50 * 112 + 100])
    }

    @Test fun `finds the eyes, the nose and the mouth of a face in a wide photo`() {
        val photo = picture(1280, 960) { _, _ -> 0 }
        val answer = YuNet.outputSizes.map { FloatArray(it) }
        // One face in the middle grid, in column 10 and row 5. Its square is 640, half of the photo.
        val cell = 5 * 40 + 10
        answer[1][cell] = 1f
        answer[4][cell] = 1f
        answer[7][cell * 4 + 2] = ln(4f)
        answer[7][cell * 4 + 3] = ln(4f)
        for (i in 0 until 5) {
            answer[10][cell * 10 + i * 2] = i.toFloat()
            answer[10][cell * 10 + i * 2 + 1] = -1f
        }
        val fitted = Letterbox.fit(photo, YuNet.SIZE, padding = 0)
        val faces = YuNet.faces(answer, fitted)
        val spots = Landmarks.of(faces, answer, photo, fitted).single()!!
        spots.forEachIndexed { i, spot -> near(Spot((10 + i) * 32.0, 4 * 32.0), spot) }
        assertNull(Landmarks.of(faces.map { it.copy(x = 0.0) }, answer, photo, fitted).single())
    }
}
