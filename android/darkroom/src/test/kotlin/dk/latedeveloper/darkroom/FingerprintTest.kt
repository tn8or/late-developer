package dk.latedeveloper.darkroom

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class FingerprintTest {
    private val photo = drawn(400, 300) { x, y -> grey((x * 255 / 400 + 40 * (y / 60 % 2)).coerceAtMost(255)) }

    @Test fun `the look is the same at another size`() {
        val smaller = drawn(200, 150) { x, y -> photo.argb[y * 2 * 400 + x * 2] }
        assertTrue((Look.of(photo) xor Look.of(smaller)).countOneBits() <= 2)
    }

    @Test fun `another picture has another look`() {
        val other = drawn(400, 300) { x, _ -> grey(255 - x * 255 / 400) }
        assertTrue((Look.of(photo) xor Look.of(other)).countOneBits() > 20)
    }

    @Test fun `a recompressed copy is recognised, a photo a second later isn't`() {
        val known = Fingerprint.of(1_000, "Pixel 9", 0xFFuL)
        assertEquals(known, Fingerprint.match(Fingerprint.of(1_000, " pixel 9", 0xFDuL), listOf(known, Fingerprint.of(5, "x", 1uL))))
        assertNull(Fingerprint.match(Fingerprint.of(1_001, "Pixel 9", 0xFFuL), listOf(known)))
        assertNull(Fingerprint.match(Fingerprint.of(1_000, "Galaxy", 0xFFuL), listOf(known)))
        assertNull(Fingerprint.match(Fingerprint.of(1_000, "Pixel 9", 0xFFFFFFuL), listOf(known)))
    }

    @Test fun `two that fit are one too many`() {
        val burst = listOf(Fingerprint.of(1_000, "Pixel 9", 0xF0uL), Fingerprint.of(1_000, "Pixel 9", 0x0FuL))
        assertNull(Fingerprint.match(Fingerprint.of(1_000, "Pixel 9", 0xFFuL), burst))
    }

    @Test fun `a photo without a capture time only equals itself`() {
        val known = Fingerprint.withoutTime(1_000, 0xFFuL)
        assertNotEquals(known, Fingerprint.of(1_000, null, 0xFFuL))
        assertEquals(known, Fingerprint.match(known, listOf(known)))
        assertNull(Fingerprint.match(Fingerprint.withoutTime(1_000, 0xFEuL), listOf(known)))
    }
}
