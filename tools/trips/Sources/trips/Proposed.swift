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
    /// A trip goes on after this long without photos, and longer if the next one is taken near the last.
    static let gapHours: Int64 = 36
    static let quietDays: Int64 = 3
    static let quietKilometres = 100.0
    static let halfYear: Int64 = 182 * 86_400
    static let eventGap: Int64 = 3 * 3_600
    static let eventKilometres = 5.0
    static let eventMinMoments = 4
    static let eventMinPhotos = 8
    static let eventTimesUsual = 3.0
    /// For the hours before and after, such as the preparations the day before.
    static let aroundMinMoments = 3
    static let aroundTimesUsual = 2.0
    static let momentSeconds: Int64 = 600
    static let bar = 0.3
    static let sameSeries = 0.12
    static let sameMoment = 0.35
    static let sameThing = 0.35
    static let sameShotSeconds: Int64 = 15
    static let aroundSeconds: Int64 = 3_600
    static let few = 3
    static let fair = 0.2

    struct Place: Hashable { var latitude: Double, longitude: Double }

    static func find(_ photos: [PhotoFacts]) -> [Series] {
        let sorted = photos.filter { !$0.isScreenshot && !$0.isDocument }.sorted { ($0.taken.seconds, $0.id) < ($1.taken.seconds, $1.id) }
        let placed = withPlaces(sorted)
        let trips = trips(placed, usualFrom: sorted)
        let away = Set(trips.joined().map(\.id))
        let found = trips.map { Series(kind: .trip, photos: $0) }
            + events(placed.filter { !away.contains($0.id) }).map { Series(kind: .event, photos: $0) }
        return found.sorted { $0.photos[0].taken.seconds < $1.photos[0].taken.seconds }
    }

    /// Big cameras rarely know where they are. A photo without a place gets the one of the photo nearest in time, within a day.
    private static func withPlaces(_ sorted: [PhotoFacts]) -> [PhotoFacts] {
        var before: [PhotoFacts?] = [], after: [PhotoFacts?] = []
        var last: PhotoFacts?
        for photo in sorted {
            if place(photo) != nil { last = photo }
            before.append(last)
        }
        last = nil
        for photo in sorted.reversed() {
            if place(photo) != nil { last = photo }
            after.append(last)
        }
        after.reverse()
        return sorted.indices.map { index in
            var photo = sorted[index]
            func distance(_ other: PhotoFacts) -> Int64 { abs(other.taken.seconds - photo.taken.seconds) }
            let nearest = [before[index], after[index]].compactMap(\.self).min { distance($0) < distance($1) }
            if place(photo) == nil, let nearest, distance(nearest) <= 86_400 {
                photo.latitude = nearest.latitude
                photo.longitude = nearest.longitude
            }
            return photo
        }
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

    private static func trips(_ sorted: [PhotoFacts], usualFrom library: [PhotoFacts]) -> [[PhotoFacts]] {
        var usual: [Int64: [Place]] = [:]
        var trips: [[PhotoFacts]] = []
        var isOpen = false
        for photo in sorted {
            guard let here = place(photo) else { continue }
            let fortnight = photo.taken.day / 14
            let places = usual[fortnight] ?? usualPlaces(library, around: photo.taken.seconds)
            usual[fortnight] = places
            if places.contains(where: { kilometres(here, $0) <= awayKilometres }) {
                isOpen = false
            } else if isOpen, goesOn(from: trips.last!.last!, to: photo) {
                trips[trips.count - 1].append(photo)
            } else {
                trips.append([photo])
                isOpen = true
            }
        }
        return trips.filter { $0.count >= 3 }
    }

    private static func goesOn(from last: PhotoFacts, to photo: PhotoFacts) -> Bool {
        let gap = photo.taken.seconds - last.taken.seconds
        if gap <= gapHours * 3_600 { return true }
        return gap <= quietDays * 86_400 && kilometres(place(last)!, place(photo)!) <= quietKilometres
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
        /// How many moments a stretch usually has around then.
        func usual(_ index: Int) -> Double {
            let near = sizes.filter { abs($0.time - sizes[index].time) <= halfYear }.map(\.moments).sorted()
            return Double(near[near.count / 2])
        }
        func isBusy(_ index: Int, atLeast: Int, times: Double) -> Bool {
            Double(sizes[index].moments) >= max(Double(atLeast), times * usual(index))
        }
        var events: [[PhotoFacts]] = []
        var taken = Set<Int>()
        for index in groups.indices where !taken.contains(index) && groups[index].count >= eventMinPhotos
            && isBusy(index, atLeast: eventMinMoments, times: eventTimesUsual) {
            // Busy hours up to a day before and after in the same place are the same event, also with a quiet moment in between.
            var first = index, last = index
            func joins(_ other: Int) -> Bool {
                !taken.contains(other) && isBusy(other, atLeast: aroundMinMoments, times: aroundTimesUsual) && isNear(groups[other][0], groups[index])
            }
            var other = index - 1
            while other >= 0, groups[first][0].taken.seconds - groups[other].last!.taken.seconds <= 86_400 {
                if joins(other) { first = other }
                other -= 1
            }
            other = index + 1
            while other < groups.count, groups[other][0].taken.seconds - groups[last].last!.taken.seconds <= 86_400 {
                if joins(other) { last = other }
                other += 1
            }
            let together = (first...last).filter { !taken.contains($0) && isNear(groups[$0][0], groups[index]) }
            taken.formUnion(together)
            events.append(together.flatMap { groups[$0] })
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
    static func choose(_ all: [PhotoFacts], likeness: Likeness? = nil) -> [PhotoFacts] {
        let photos = all.sorted { ($0.taken.seconds, $0.id) < ($1.taken.seconds, $1.id) }
        var left = zip(photos, worth(photos)).map { (photo: $0, worth: $1) }
        var chosen: [PhotoFacts] = []
        func value(_ one: (photo: PhotoFacts, worth: Double)) -> Double {
            let seen = chosen.map { sameness($0, one.photo, likeness) }.max() ?? 0
            return one.worth - seen - sameSeries * log(1 + Double(chosen.count))
        }
        while true {
            left.removeAll { one in chosen.contains { isSameShot($0, one.photo, likeness) } }
            if left.isEmpty { break }
            let values = left.map(value)
            let best = values.indices.max { values[$0] < values[$1] }!
            // A small series still gets its few photos, if they are fair.
            if values[best] < bar, chosen.count >= few || left[best].photo.rank < fair { break }
            chosen.append(left.remove(at: best).photo)
        }
        return chosen.sorted { ($0.taken.seconds, $0.id) < ($1.taken.seconds, $1.id) }
    }

    /// How good a photo is in the whole library, in its series and among those taken around the same time, in equal parts.
    /// Without the last one, a bright morning would leave nothing for a dark evening.
    private static func worth(_ photos: [PhotoFacts]) -> [Double] {
        let own = ranks(photos.map(\.rank))
        return photos.indices.map { index in
            let photo = photos[index]
            let around = photos.filter { abs($0.taken.seconds - photo.taken.seconds) <= aroundSeconds }
            let others = Double(around.count - 1)
            // Best of two or three says little, so then the series counts instead.
            let trust = min(others / 5, 1)
            let local = others > 0 ? Double(around.count { $0.rank < photo.rank }) / others : 0
            return (photo.rank + own[index] + trust * local + (1 - trust) * own[index]) / 3
        }
    }

    /// Posed again, one of a burst, an edited copy, or the same thing from the same angle at another time.
    private static func isSameShot(_ a: PhotoFacts, _ b: PhotoFacts, _ likeness: Likeness?) -> Bool {
        if likeness?.between(a.id, b.id) == 1 { return true }
        let apart = abs(a.taken.seconds - b.taken.seconds)
        if apart <= sameShotSeconds { return true }
        guard apart <= 120, let look = a.look, let other = b.look else { return false }
        return (look ^ other).nonzeroBitCount <= 10
    }

    /// How much a photo loses because of one already chosen: more the closer in time, or if it shows the same thing.
    private static func sameness(_ a: PhotoFacts, _ b: PhotoFacts, _ likeness: Likeness?) -> Double {
        let apart = Double(abs(a.taken.seconds - b.taken.seconds)) / Double(momentSeconds)
        return max(sameMoment * max(0, 1 - apart), sameThing * (likeness?.between(a.id, b.id) ?? 0))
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
