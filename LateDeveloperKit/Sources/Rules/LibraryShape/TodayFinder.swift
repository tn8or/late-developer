/// The rules for finding trips and events as they were on 27 December 2026. A copy, so they can still be measured next to the new
/// ones when SeriesFinder has those (LATE-90). Goes away with the measuring (LATE-84).
enum TodayFinder {
    /// Those with too few photos to be offered are left out.
    static func find(_ photos: [PhotoFacts]) -> (trips: [[PhotoFacts]], events: [[PhotoFacts]]) {
        let sorted = photos.filter(\.isPhotograph).sorted(by: PhotoFacts.byTime)
        let trips = trips(sorted)
        let onTrips = Set(trips.joined().map(\.id))
        return (trips.filter { $0.count >= 3 }, events(sorted.filter { !onTrips.contains($0.id) }))
    }

    private static func trips(_ sorted: [PhotoFacts]) -> [[PhotoFacts]] {
        guard let home = home(sorted) else { return [] }
        var groups: [[PhotoFacts]] = []
        var previous: PhotoFacts?
        for photo in sorted {
            guard let place = photo.place else { continue }
            guard kilometres(place, home) > 50 else {
                previous = nil
                continue
            }
            if let previous, photo.taken.seconds - previous.taken.seconds <= 36 * hour {
                groups[groups.count - 1].append(photo)
            } else {
                groups.append([photo])
            }
            previous = photo
        }
        return groups.filter { $0.last!.taken.seconds - $0.first!.taken.seconds <= 30 * day }
    }

    /// The middle of the tenth-of-a-degree square with photos from most different days.
    private static func home(_ sorted: [PhotoFacts]) -> (latitude: Double, longitude: Double)? {
        let placed = sorted.filter { $0.place != nil }
        let squares = Dictionary(grouping: placed) { photo in
            [(photo.latitude! * 10).rounded(.down), (photo.longitude! * 10).rounded(.down)]
        }.values
        func size(_ group: [PhotoFacts]) -> (Int, Int, Int64) {
            (Set(group.map(\.taken.day)).count, group.count, -group[0].taken.seconds)
        }
        guard let square = squares.max(by: { size($0) < size($1) }) else { return nil }
        let count = Double(square.count)
        return (square.map { $0.latitude! }.reduce(0, +) / count, square.map { $0.longitude! }.reduce(0, +) / count)
    }

    private static func events(_ sorted: [PhotoFacts]) -> [[PhotoFacts]] {
        var groups: [[PhotoFacts]] = []
        for photo in sorted {
            if let group = groups.last, continues(group, with: photo) {
                groups[groups.count - 1].append(photo)
            } else {
                groups.append([photo])
            }
        }
        return groups.filter { $0.count >= 8 }
    }

    private static func continues(_ group: [PhotoFacts], with photo: PhotoFacts) -> Bool {
        if photo.taken.seconds - group.last!.taken.seconds > 3 * hour { return false }
        if photo.taken.seconds - group.first!.taken.seconds > 24 * hour { return false }
        guard let start = group.lazy.compactMap(\.place).first, let place = photo.place else { return true }
        return kilometres(start, place) <= 5
    }
}
