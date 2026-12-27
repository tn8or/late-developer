/// Tells whether two photos show the same thing, from a description of each picture as a list of numbers.
/// A platform that can't describe pictures goes without, and then only the time tells two shots of the same thing.
public struct PictureLikeness: Sendable {
    private let descriptions: [String: [Float]]
    private let limit: Double

    /// By photo. From `limit` on, two pictures count as different. See `limit(of:)`.
    public init(_ descriptions: [String: [Float]], limit: Double) {
        self.descriptions = descriptions
        self.limit = limit
    }

    /// What counts as alike is measured in the library itself: closer than 99 of 100 pairs from different days.
    /// A few hundred photos from all over the library are enough. Nil if there are too few to tell, or nearly all are the same picture.
    public static func limit(of photos: [(taken: Moment, description: [Float])]) -> Double? {
        guard photos.count >= 20 else { return nil }
        var distances: [Double] = []
        // Evenly spread pairs, the same ones every time.
        for step in stride(from: 7, to: photos.count, by: max(1, photos.count / 60)) {
            for (a, b) in zip(photos, photos.dropFirst(step)) where abs(a.taken.seconds - b.taken.seconds) > day {
                if let distance = distance(a.description, b.description) { distances.append(distance) }
            }
        }
        guard distances.count >= 100 else { return nil }
        let limit = distances.sorted()[distances.count / 100]
        return limit > 0 ? limit : nil
    }

    /// From 0 for different things to 1 for the same: 1 up to half the limit. Nil if either has no description.
    func between(_ a: PhotoFacts, _ b: PhotoFacts) -> Double? {
        guard let a = descriptions[a.id], let b = descriptions[b.id], let distance = Self.distance(a, b) else { return nil }
        return min(max(2 * (1 - distance / limit), 0), 1)
    }

    private static func distance(_ a: [Float], _ b: [Float]) -> Double? {
        guard a.count == b.count else { return nil }
        var sum = 0.0
        for index in a.indices {
            let apart = Double(a[index]) - Double(b[index])
            sum += apart * apart
        }
        return sum.squareRoot()
    }
}
