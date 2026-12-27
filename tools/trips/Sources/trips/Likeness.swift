import Foundation

/// Tells whether two photos show the same thing, from Apple's description of each picture.
/// What counts as close is measured in the library itself: closer than 99 of 100 pairs from different days.
struct Likeness {
    private let prints: [String: [Float]]
    let limit: Double

    /// Nil if the photos have no descriptions, as in a made-up library.
    init?(_ seen: [Seen]) {
        let described = seen.filter { $0.print != nil && $0.seconds != nil }
        guard described.count >= 20 else { return nil }
        let prints = Dictionary(uniqueKeysWithValues: described.map { photo in
            (String(photo.number), photo.print!.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) })
        })
        var distances: [Double] = []
        // Evenly spread pairs, the same ones every time.
        for step in stride(from: 7, to: described.count, by: max(1, described.count / 60)) {
            for index in 0..<(described.count - step) {
                let a = described[index], b = described[index + step]
                if abs(a.seconds! - b.seconds!) > 86_400 { distances.append(Self.distance(prints[String(a.number)]!, prints[String(b.number)]!)) }
            }
        }
        guard distances.count >= 100 else { return nil }
        self.prints = prints
        limit = distances.sorted()[distances.count / 100]
    }

    func distance(_ a: String, _ b: String) -> Double? {
        guard let a = prints[a], let b = prints[b], a.count == b.count else { return nil }
        return Self.distance(a, b)
    }

    /// From 0 for different things to 1 for the same: 1 up to half the limit, and 0 from the limit on.
    func between(_ a: String, _ b: String) -> Double {
        distance(a, b).map { min(max(2 * (1 - $0 / limit), 0), 1) } ?? 0
    }

    private static func distance(_ a: [Float], _ b: [Float]) -> Double {
        var sum: Float = 0
        for index in a.indices { sum += (a[index] - b[index]) * (a[index] - b[index]) }
        return Double(sum).squareRoot()
    }
}
