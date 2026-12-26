package dk.latedeveloper.rules

/** SplitMix64: the same seed gives the same choices on both platforms. */
class SeededRandom(private var state: ULong) {
    fun nextBits(): ULong {
        state += 0x9e3779b97f4a7c15uL
        var z = state
        z = (z xor (z shr 30)) * 0xbf58476d1ce4e5b9uL
        z = (z xor (z shr 27)) * 0x94d049bb133111ebuL
        return z xor (z shr 31)
    }

    /** From 0 up to, but not including, 1. */
    fun nextDouble(): Double = (nextBits() shr 11).toDouble() / (1L shl 53).toDouble()

    /** From 0 up to, but not including, [count]. */
    fun nextIndex(count: Int): Int = (nextDouble() * count).toInt()
}
