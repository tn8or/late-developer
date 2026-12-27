import Foundation
import Rules

/// A series that has been picked, while its photos are looked at more closely. It is only in memory, so after a stop another one may be picked.
struct SeriesInProgress {
    private let plan: Plan
    /// Photos from all over the library, that tell how alike two pictures from different days usually are.
    private let sample: [PhotoFacts]
    private var looks: [String: CloserLook] = [:]
    private var left: [String]

    /// `known` is what counts as alike here, if that has been measured already.
    init(_ plan: Plan, in library: [PhotoFacts], known: Double?) {
        self.plan = plan
        sample = known != nil ? [] : library.filter { $0.isSeen && !$0.isScreenshot && !$0.isDocument }
            .map { (fingerprint($0.id), $0) }.sorted { $0.0 < $1.0 }.prefix(200).map(\.1)
            .sorted { ($0.taken.seconds, $0.id) < ($1.taken.seconds, $1.id) }
        let series = plan.from.map(\.id), others = Set(series)
        left = series + sample.map(\.id).filter { !others.contains($0) }
    }

    var kind: Suggestion.Kind { plan.kind }
    var isDone: Bool { left.isEmpty }

    mutating func next(_ count: Int) -> [String] {
        defer { left.removeFirst(min(count, left.count)) }
        return Array(left.prefix(count))
    }

    mutating func add(_ look: CloserLook, of photo: String) { looks[photo] = look }

    /// How far apart two pictures are when they count as different. Nil if there are too few to tell.
    func limit() -> Double? {
        PictureLikeness.limit(of: sample.compactMap { photo in looks[photo.id]?.description.map { (taken: photo.taken, description: $0) } })
    }

    /// The photos to suggest. Without a limit only the time tells two shots of the same thing.
    func choose(limit: Double?) -> [String] {
        let photos = plan.from.map { photo in
            var photo = photo
            photo.faces = looks[photo.id]?.faces ?? []
            return photo
        }
        let likeness = limit.map { PictureLikeness(looks.compactMapValues(\.description), limit: $0) }
        return SeriesFinder.choose(photos, likeness: likeness)?.map(\.id) ?? plan.photos
    }
}
