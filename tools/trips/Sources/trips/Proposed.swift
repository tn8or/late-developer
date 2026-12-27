import Foundation
import Rules

/// Photos that belong together, in the order they were taken.
struct Series {
    var kind: Suggestion.Kind
    var photos: [PhotoFacts]
}

/// The rules proposed in LATE-81. If they turn out well they move to LateDeveloperKit and android/rules.
enum Proposed {
    // First guesses. Tommy's own series decide what they should be.
    static let awayKilometres = 50.0
    static let gapDays = 3
    static let halfYear: Int64 = 182 * 86_400
    static let eventGap: Int64 = 3 * 3_600
    static let eventKilometres = 5.0
    static let eventMinMoments = 4
    static let eventTimesUsual = 3.0
    static let momentSeconds: Int64 = 600
    static let bar = 0.6
    static let sameMoment = 0.4
    static let sameDay = 0.07
    static let sameSeries = 0.08

    struct Place: Hashable { var latitude: Double, longitude: Double }

    static func find(_ photos: [PhotoFacts]) -> [Series] {
        let sorted = photos.filter { !$0.isScreenshot && !$0.isDocument }.sorted { ($0.taken.seconds, $0.id) < ($1.taken.seconds, $1.id) }
        let trips = trips(sorted)
        let away = Set(trips.joined().map(\.id))
        let found = trips.map { Series(kind: .trip, photos: $0) }
            + events(sorted.filter { !away.contains($0.id) }).map { Series(kind: .event, photos: $0) }
        return found.sorted { $0.photos[0].taken.seconds < $1.photos[0].taken.seconds }
    }

    // MARK: Where you usually are

    /// Places with photos from at least a third as many different months as the place with most, half a year to each side.
    static func usualPlaces(_ photos: [PhotoFacts], around time: Int64) -> [Place] {
        let near = photos.filter { abs($0.taken.seconds - time) <= halfYear }
        let places = byMonths(near)
        // Too little to go by around that time, so the whole library decides.
        let known = (places.first?.months ?? 0) >= 3 ? places : byMonths(photos)
        guard let top = known.first else { return [] }
        return [top.place] + known.dropFirst().filter { $0.months >= 3 && $0.months * 3 >= top.months }.map(\.place)
    }

    /// Tenth-of-a-degree squares, the one with photos from most different months first.
    private static func byMonths(_ photos: [PhotoFacts]) -> [(place: Place, months: Int)] {
        let squares = Dictionary(grouping: photos.filter { place($0) != nil }) { photo in
            [(photo.latitude! * 10).rounded(.down), (photo.longitude! * 10).rounded(.down)]
        }.values
        return squares.map { square in
            let count = Double(square.count)
            return (
                place: Place(
                    latitude: square.map { $0.latitude! }.reduce(0, +) / count,
                    longitude: square.map { $0.longitude! }.reduce(0, +) / count
                ),
                months: Set(square.map { $0.taken.date.year * 12 + $0.taken.date.month }).count,
                days: Set(square.map(\.taken.day)).count, first: square[0].taken.seconds
            )
        }
        .sorted { ($0.months, $0.days, -$0.first) > ($1.months, $1.days, -$1.first) }
        .map { ($0.place, $0.months) }
    }

    // MARK: Trips

    private static func trips(_ sorted: [PhotoFacts]) -> [[PhotoFacts]] {
        var usual: [Int64: [Place]] = [:]
        var trips: [[PhotoFacts]] = []
        var isOpen = false
        var withoutPlace: [PhotoFacts] = []
        for photo in sorted {
            guard let here = place(photo) else {
                if isOpen { withoutPlace.append(photo) }
                continue
            }
            let fortnight = photo.taken.day / 14
            let places = usual[fortnight] ?? usualPlaces(sorted, around: photo.taken.seconds)
            usual[fortnight] = places
            guard !places.contains(where: { kilometres(here, $0) <= awayKilometres }) else {
                isOpen = false
                withoutPlace = []
                continue
            }
            if isOpen, photo.taken.seconds - trips.last!.last!.taken.seconds <= Int64(gapDays) * 86_400 {
                trips[trips.count - 1] += withoutPlace + [photo]
            } else {
                trips.append([photo])
            }
            withoutPlace = []
            isOpen = true
        }
        return trips.filter { $0.count >= 3 }
    }

    // MARK: Events

    /// Stretches with clearly more moments than usual. Forty shots of one cat are one moment.
    private static func events(_ sorted: [PhotoFacts]) -> [[PhotoFacts]] {
        var groups: [[PhotoFacts]] = []
        for photo in sorted {
            if let last = groups.last, photo.taken.seconds - last.last!.taken.seconds <= eventGap, isNear(photo, last) {
                groups[groups.count - 1].append(photo)
            } else {
                groups.append([photo])
            }
        }
        let sizes = groups.map { (time: $0[0].taken.seconds, moments: moments($0)) }
        let busy = zip(groups, sizes).filter { _, size in
            let near = sizes.filter { abs($0.time - size.time) <= halfYear }.map(\.moments).sorted()
            return Double(size.moments) >= max(Double(eventMinMoments), eventTimesUsual * Double(near[near.count / 2]))
        }.map(\.0)

        // Several busy days in a row in one place are one event.
        var events: [[PhotoFacts]] = []
        for group in busy {
            if let last = events.last, group[0].taken.seconds - last.last!.taken.seconds <= 86_400,
               group.contains(where: { place($0) != nil }), last.contains(where: { place($0) != nil }), isNear(group.first { place($0) != nil }!, last) {
                events[events.count - 1] += group
            } else {
                events.append(group)
            }
        }
        return events
    }

    static func moments(_ sorted: [PhotoFacts]) -> Int {
        var count = 0
        var began = Int64.min / 2
        for photo in sorted where photo.taken.seconds - began > momentSeconds {
            count += 1
            began = photo.taken.seconds
        }
        return count
    }

    private static func isNear(_ photo: PhotoFacts, _ group: [PhotoFacts]) -> Bool {
        guard let here = place(photo), let start = group.lazy.compactMap(place).first else { return true }
        return kilometres(here, start) <= eventKilometres
    }

    // MARK: Which photos stay

    /// Every photo has to get over a bar, which rises with what is already chosen. So there is no fixed number.
    static func choose(_ photos: [PhotoFacts]) -> [PhotoFacts] {
        let own = ranks(photos.map(\.rank))
        var left = zip(photos, own).map { (photo: $0, worth: ($0.rank + $1) / 2) }
        // Holds a day back in favour of the others, so it means nothing when there is only one.
        let fairness = sameDay * (1 - 1 / Double(max(Set(photos.map(\.taken.day)).count, 1)))
        var chosen: [PhotoFacts] = []
        func value(_ one: (photo: PhotoFacts, worth: Double)) -> Double {
            let isSeen = chosen.contains { isSameMoment($0, one.photo) }
            let fromDay = chosen.count { $0.taken.day == one.photo.taken.day }
            return one.worth - (isSeen ? sameMoment : 0) - fairness * Double(fromDay) - sameSeries * log(1 + Double(chosen.count))
        }
        while !left.isEmpty {
            let values = left.map(value)
            let best = values.indices.max { values[$0] < values[$1] }!
            if values[best] < bar { break }
            chosen.append(left.remove(at: best).photo)
        }
        return chosen.sorted { ($0.taken.seconds, $0.id) < ($1.taken.seconds, $1.id) }
    }

    /// Taken close together, or looking the same on the same day.
    private static func isSameMoment(_ a: PhotoFacts, _ b: PhotoFacts) -> Bool {
        if abs(a.taken.seconds - b.taken.seconds) <= momentSeconds { return true }
        guard a.taken.day == b.taken.day, let look = a.look, let other = b.look else { return false }
        return (look ^ other).nonzeroBitCount <= 10
    }

    static func place(_ photo: PhotoFacts) -> Place? {
        guard let latitude = photo.latitude, let longitude = photo.longitude else { return nil }
        return Place(latitude: latitude, longitude: longitude)
    }

    private static func kilometres(_ a: Place, _ b: Place) -> Double {
        let rad = Double.pi / 180
        let s = sin((b.latitude - a.latitude) * rad / 2), t = sin((b.longitude - a.longitude) * rad / 2)
        let h = s * s + cos(a.latitude * rad) * cos(b.latitude * rad) * t * t
        return 2 * 6_371 * asin(min(h, 1).squareRoot())
    }
}
