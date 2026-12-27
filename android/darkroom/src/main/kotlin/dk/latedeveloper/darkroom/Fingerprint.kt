package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.Picture

/** What a photo looks like in 64 bits: whether each spot of a tiny grey copy is brighter than its neighbour. */
object Look {
    private const val COLUMNS = 9
    private const val ROWS = 8

    fun of(picture: Picture): ULong {
        val sums = LongArray(COLUMNS * ROWS)
        val counts = IntArray(COLUMNS * ROWS)
        for (y in 0 until picture.height) for (x in 0 until picture.width) {
            val spot = y * ROWS / picture.height * COLUMNS + x * COLUMNS / picture.width
            sums[spot] += brightness(picture.argb[y * picture.width + x]).toLong()
            counts[spot]++
        }
        var bits = 0uL
        for (row in 0 until ROWS) for (column in 0 until COLUMNS - 1) {
            fun at(c: Int) = sums[row * COLUMNS + c].toDouble() / counts[row * COLUMNS + c].coerceAtLeast(1)
            bits = (bits shl 1) or if (at(column) > at(column + 1)) 1uL else 0uL
        }
        return bits
    }
}

/** 0 to 255. */
internal fun brightness(argb: Int): Int = (2126 * (argb shr 16 and 255) + 7152 * (argb shr 8 and 255) + 722 * (argb and 255)) / 10_000

/**
 * Names a photo in a way that will hold on another phone, where Android gives it another number:
 * the capture time on the camera's own clock, the camera, and the [Look].
 */
object Fingerprint {
    private const val TIMED = "1"
    private const val UNTIMED = "0"
    internal const val MOST_BITS_APART = 10

    fun of(takenLocal: Long, camera: String?, look: ULong): String = name(TIMED, takenLocal, camera, look)

    /** Without a capture time there is always doubt, so this one only equals itself. */
    fun withoutTime(addedAt: Long, look: ULong): String = name(UNTIMED, addedAt, null, look)

    /** The one in [among] that is the same photo, or null if there is none or any doubt. */
    fun match(fingerprint: String, among: Collection<String>): String? {
        if (fingerprint in among) return fingerprint
        val (kind, time, camera, look) = fingerprint.split("-").takeIf { it.size == 4 } ?: return null
        if (kind != TIMED) return null
        return among.filter { other ->
            val parts = other.split("-")
            parts.size == 4 && parts[0] == TIMED && parts[1] == time && parts[2] == camera &&
                (parts[3].toULong(16) xor look.toULong(16)).countOneBits() <= MOST_BITS_APART
        }.singleOrNull()
    }

    private fun name(kind: String, time: Long, camera: String?, look: ULong): String {
        // FNV-1a, so the name of the camera itself isn't stored.
        val hash = camera.orEmpty().trim().lowercase().encodeToByteArray()
            .fold(0x811c9dc5u) { hash, byte -> (hash xor byte.toUByte().toUInt()) * 0x01000193u }
        return "$kind-${time.toULong().toString(16)}-${hash.toString(16)}-${look.toString(16)}"
    }
}
