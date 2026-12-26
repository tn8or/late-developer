/// SplitMix64: the same seed gives the same choices on both platforms.
public struct SeededRandom: Sendable {
    private var state: UInt64

    public init(seed: UInt64) { state = seed }

    mutating func nextBits() -> UInt64 {
        state &+= 0x9e37_79b9_7f4a_7c15
        var z = state
        z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
        z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
        return z ^ (z >> 31)
    }

    /// From 0 up to, but not including, 1.
    public mutating func nextDouble() -> Double { Double(nextBits() >> 11) / Double(1 << 53 as UInt64) }

    /// From 0 up to, but not including, `count`.
    public mutating func nextIndex(_ count: Int) -> Int { Int(nextDouble() * Double(count)) }
}
