/// Photos that belong together, in the order they were taken.
public struct FoundSeries: Equatable, Sendable {
    public var kind: Suggestion.Kind
    public var photos: [PhotoFacts]
}

public enum SeriesFinder {
    /// Trips first, then events, then earlier years, each by time.
    public static func find(_ photos: [PhotoFacts], now: Moment) -> [FoundSeries] {
        let (placed, trips, events) = groups(photos)
        func rested(_ group: [PhotoFacts]) -> Bool { isRested(group, now: now) }

        // A trip or an event is told as a whole first, not a week of it because of the date.
        let waiting = Set((trips + events).filter { !$0.contains(where: \.wasInSeries) }.joined().map(\.id))
        var years: [Int64: [PhotoFacts]] = [:]
        for photo in placed where !waiting.contains(photo.id) {
            if let year = photo.taken.anniversary(of: now) { years[year, default: []].append(photo) }
        }
        return trips.filter(rested).compactMap { offer(.trip, $0) }
            + events.filter(rested).compactMap { offer(.event, $0) }
            + years.sorted { $0.key < $1.key }.compactMap { offer(.earlierYear, $0.value) }
    }

    /// What to look at first: the rest of the largest trip or event that can't be offered before it has been seen.
    /// Empty if one can be offered already. In a random order, nearly the whole library would have to be seen before any trip was.
    /// One with too many photos `outOfReach` is passed over, as it can't be seen whole now.
    /// Only for Apple, where the library knows time and place without opening a photo.
    public static func toLookAt(_ photos: [PhotoFacts], outOfReach: Set<String> = [], now: Moment) -> [String] {
        let (_, trips, events) = groups(photos)
        let waiting = (trips + events).filter { group in
            isRested(group, now: now) && !group.contains(where: \.wasInSeries) && group.count { !$0.isUnavailable } >= Proposals.seriesMin
                && isNearlyAll(group.count { $0.isSeen || !outOfReach.contains($0.id) }, of: group)
        }
        if waiting.contains(where: isSeen) { return [] }
        // The first of the largest, so it is the same one until it is done.
        return waiting.reduce([]) { $1.count > $0.count ? $1 : $0 }.filter { !$0.isSeen && !outOfReach.contains($0.id) }.map(\.id)
    }

    /// Every photo on a trip or in an event, whether it can be offered or not.
    public static func together(_ photos: [PhotoFacts]) -> Set<String> {
        let (_, trips, events) = groups(photos)
        return Set((trips + events).joined().map(\.id))
    }

    private static func groups(_ photos: [PhotoFacts]) -> (placed: [PhotoFacts], trips: [[PhotoFacts]], events: [[PhotoFacts]]) {
        let library = photos.filter(\.isPhotograph).sorted(by: PhotoFacts.byTime)
        let placed = withPlaces(library)
        let trips = Trips(library: library).find(in: placed)
        let onTrips = Set(trips.joined().map(\.id))
        return (placed, trips, Events(placed.filter { !onTrips.contains($0.id) }).find())
    }

    private static func isRested(_ group: [PhotoFacts], now: Moment) -> Bool {
        now.seconds - group.last!.taken.seconds >= Int64(Proposals.restDays) * day
    }

    private static func isSeen(_ group: [PhotoFacts]) -> Bool { isNearlyAll(group.count(where: \.isSeen), of: group) }
    private static func isNearlyAll(_ count: Int, of group: [PhotoFacts]) -> Bool { count * 10 >= group.count * 9 }

    /// A group is offered once. What the user left out then isn't offered as a new series.
    /// It waits until nearly all of it has been looked at, as half a trip gives a poor choice.
    private static func offer(_ kind: Suggestion.Kind, _ group: [PhotoFacts]) -> FoundSeries? {
        if group.contains(where: \.wasInSeries) { return nil }
        if !isSeen(group) { return nil }
        let free = group.filter { !$0.isUnavailable && $0.isSeen }
        if free.count < Proposals.seriesMin { return nil }
        // Those shown on their own only come along. They don't make a series by themselves.
        let photos = kind == .earlierYear ? free : group.filter { (!$0.isUnavailable || $0.mayJoinSeries) && $0.isSeen }
        return FoundSeries(kind: kind, photos: photos)
    }

    // MARK: Photos without a place

    /// Big cameras rarely know where they are. A photo without a place gets the one of the photo nearest in time, within a day.
    /// A phone that usually knows only borrows from itself, as two people's phones can be in different places.
    private static func withPlaces(_ library: [PhotoFacts]) -> [PhotoFacts] {
        let byCamera = Dictionary(grouping: library.filter { $0.place != nil && $0.camera != nil }) { $0.camera! }
        func own(_ photo: PhotoFacts) -> [PhotoFacts]? { photo.camera.flatMap { byCamera[$0] } }
        // Phones first, so a big camera can borrow from a phone photo that got its place that way.
        let phones = library.map { photo in own(photo).map { borrow(photo, from: $0) } ?? photo }
        let known = phones.filter { $0.place != nil }
        return phones.map { photo in own(photo) == nil ? borrow(photo, from: known) : photo }
    }

    private static func borrow(_ photo: PhotoFacts, from known: [PhotoFacts]) -> PhotoFacts {
        if photo.place != nil { return photo }
        let time = photo.taken.seconds
        let after = known.firstIndex(from: time)
        func apart(_ other: PhotoFacts) -> Int64 { abs(other.taken.seconds - time) }
        guard let nearest = known[max(after - 1, 0)..<min(after + 1, known.count)].min(by: { apart($0) < apart($1) }),
              apart(nearest) <= day else { return photo }
        var photo = photo
        photo.latitude = nearest.latitude
        photo.longitude = nearest.longitude
        return photo
    }
}

private let halfYear = 182 * day

extension [PhotoFacts] {
    /// Where the photos taken at this time or later begin. The photos must be in the order they were taken.
    fileprivate func firstIndex(from time: Int64) -> Int {
        var low = 0, high = count
        while low < high {
            let middle = (low + high) / 2
            if self[middle].taken.seconds < time { low = middle + 1 } else { high = middle }
        }
        return low
    }
}

// MARK: Trips

/// Photos far from every place someone usually is around that time.
/// The usual places are worked out when they are needed, and are never stored, sent or shown.
private struct Trips {
    typealias Place = (latitude: Double, longitude: Double)
    typealias Visited = (place: Place, months: Int, days: Int)

    let library: [PhotoFacts]
    let always: [Visited]

    init(library: [PhotoFacts]) {
        self.library = library
        always = Self.visited(library[...])
    }

    func find(in placed: [PhotoFacts]) -> [[PhotoFacts]] {
        var usual: [Int64: [Place]] = [:]
        var trips: [[PhotoFacts]] = []
        var isOpen = false
        for photo in placed {
            guard let here = photo.place else { continue }
            let fortnight = photo.taken.day / 14
            let places = usual[fortnight] ?? usualPlaces(around: photo.taken.seconds)
            usual[fortnight] = places
            if places.contains(where: { kilometres(here, $0) <= Proposals.awayKilometres }) {
                isOpen = false
            } else if isOpen, Self.goesOn(from: trips.last!.last!, to: photo) {
                trips[trips.count - 1].append(photo)
            } else {
                trips.append([photo])
                isOpen = true
            }
        }
        return trips.filter { $0.count >= Proposals.seriesMin }
    }

    private static func goesOn(from last: PhotoFacts, to photo: PhotoFacts) -> Bool {
        let gap = photo.taken.seconds - last.taken.seconds
        if gap <= Int64(Proposals.tripGapHours) * hour { return true }
        return gap <= Int64(Proposals.tripQuietDays) * day && kilometres(last.place!, photo.place!) <= Proposals.tripQuietKilometres
    }

    /// Places with photos from at least a third as many different months as the place with most, half a year to each side,
    /// and a tenth as many days. Without the days, a few short visits would hide real trips nearby.
    private func usualPlaces(around time: Int64) -> [Place] {
        let near = Self.visited(library[library.firstIndex(from: time - halfYear)..<library.firstIndex(from: time + halfYear + 1)])
        // Too little to go by around that time, so the whole library decides.
        let known = (near.first?.months ?? 0) >= 3 ? near : always
        guard let top = known.first else { return [] }
        return [top.place] + known.dropFirst().filter { $0.months >= 3 && $0.months * 3 >= top.months && $0.days * 10 >= top.days }.map(\.place)
    }

    /// The middles of tenth-of-a-degree squares, the one with photos from most different months first.
    private static func visited(_ photos: ArraySlice<PhotoFacts>) -> [Visited] {
        let squares = Dictionary(grouping: photos.filter { $0.place != nil }) { photo in
            [(photo.latitude! * 10).rounded(.down), (photo.longitude! * 10).rounded(.down)]
        }.values
        return squares.map { square in
            let count = Double(square.count)
            let place = (square.map { $0.latitude! }.reduce(0, +) / count, square.map { $0.longitude! }.reduce(0, +) / count)
            let days = Set(square.map(\.taken.day))
            let months = Set(days.map { CivilDate(day: $0) }.map { $0.year * 12 + $0.month })
            return (visited: Visited(place: place, months: months.count, days: days.count), first: square[0])
        }
        .sorted { a, b in
            (a.visited.months, a.visited.days) != (b.visited.months, b.visited.days)
                ? (a.visited.months, a.visited.days) > (b.visited.months, b.visited.days)
                : PhotoFacts.byTime(a.first, b.first)
        }
        .map(\.visited)
    }
}

// MARK: Events

/// Stretches with clearly more happening than usual. Forty shots of one cat are one moment.
private struct Events {
    /// For the hours before and after, such as the preparations the day before.
    private static let aroundMinMoments = 3
    private static let aroundTimesUsual = 2.0

    /// Photos taken close together in time and place.
    private let groups: [[PhotoFacts]]
    private let moments: [Int]

    init(_ photos: [PhotoFacts]) {
        var groups: [[PhotoFacts]] = []
        for photo in photos {
            if let last = groups.last?.last, photo.taken.seconds - last.taken.seconds <= Int64(Proposals.eventGapHours) * hour,
               Self.isNear(photo, groups[groups.count - 1]) {
                groups[groups.count - 1].append(photo)
            } else {
                groups.append([photo])
            }
        }
        self.groups = groups
        moments = groups.map(Self.moments)
    }

    func find() -> [[PhotoFacts]] {
        let starts = groups.map { $0[0] }
        var known: [Int: Double] = [:]
        /// How many moments a stretch usually has around then.
        func usual(_ index: Int) -> Double {
            if let known = known[index] { return known }
            let time = starts[index].taken.seconds
            let near = moments[starts.firstIndex(from: time - halfYear)..<starts.firstIndex(from: time + halfYear + 1)].sorted()
            known[index] = Double(near[near.count / 2])
            return known[index]!
        }
        func isBusy(_ index: Int, atLeast: Int, times: Double) -> Bool {
            moments[index] >= atLeast && Double(moments[index]) >= times * usual(index)
        }

        var events: [[PhotoFacts]] = []
        var taken = Set<Int>()
        for index in groups.indices where !taken.contains(index) && groups[index].count >= Proposals.eventMinPhotos
            && isBusy(index, atLeast: Proposals.eventMinMoments, times: Proposals.eventTimesUsual) {
            // Busy hours up to a day before and after in the same place are the same event, also with a quiet moment in between.
            func joins(_ other: Int) -> Bool {
                !taken.contains(other) && isBusy(other, atLeast: Self.aroundMinMoments, times: Self.aroundTimesUsual)
                    && Self.isNear(starts[other], groups[index])
            }
            var first = index, last = index
            var other = index - 1
            while other >= 0, starts[first].taken.seconds - groups[other].last!.taken.seconds <= day {
                if joins(other) { first = other }
                other -= 1
            }
            other = index + 1
            while other < groups.count, starts[other].taken.seconds - groups[last].last!.taken.seconds <= day {
                if joins(other) { last = other }
                other += 1
            }
            let together = (first...last).filter { !taken.contains($0) && Self.isNear(starts[$0], groups[index]) }
            taken.formUnion(together)
            events.append(together.flatMap { groups[$0] })
        }
        return events
    }

    private static func moments(_ group: [PhotoFacts]) -> Int {
        var count = 1
        var began = group[0].taken.seconds
        for photo in group where photo.taken.seconds - began > Int64(Proposals.momentMinutes) * 60 {
            count += 1
            began = photo.taken.seconds
        }
        return count
    }

    /// Also true when either place is unknown.
    private static func isNear(_ photo: PhotoFacts, _ group: [PhotoFacts]) -> Bool {
        guard let here = photo.place, let start = group.lazy.compactMap(\.place).first else { return true }
        return kilometres(here, start) <= Proposals.eventKilometres
    }
}
