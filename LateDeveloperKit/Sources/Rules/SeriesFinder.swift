/// Photos that belong together, in the order they were taken.
public struct FoundSeries: Equatable, Sendable {
    public var kind: Suggestion.Kind
    public var photos: [PhotoFacts]
}

public enum SeriesFinder {
    /// Trips first, then events, then earlier years, each by time.
    public static func find(_ photos: [PhotoFacts], now: Moment) -> [FoundSeries] {
        let sorted = photos.filter(\.isPhotograph).sorted(by: PhotoFacts.byTime)
        let trips = trips(sorted)
        let onTrips = Set(trips.joined().map(\.id))
        func rested(_ group: [PhotoFacts]) -> Bool { now.seconds - group.last!.taken.seconds >= Int64(Proposals.restDays) * day }

        var years: [Int64: [PhotoFacts]] = [:]
        for photo in sorted {
            if let year = photo.taken.anniversary(of: now) { years[year, default: []].append(photo) }
        }
        return trips.filter(rested).compactMap { offer(.trip, $0) }
            + events(sorted.filter { !onTrips.contains($0.id) }).filter(rested).compactMap { offer(.event, $0) }
            + years.sorted { $0.key < $1.key }.compactMap { offer(.earlierYear, $0.value) }
    }

    /// 3 to 7 of the photos, or nil if fewer than three are good enough.
    /// Near-duplicates are reduced to the best one, and the choice is spread over the whole time.
    public static func choose(_ photos: [PhotoFacts]) -> [PhotoFacts]? {
        var best: [PhotoFacts] = []
        for photo in photos.filter({ $0.rank >= Proposals.seriesGoodEnough }).sorted(by: PhotoFacts.byRank)
        where !best.contains(where: { $0.isNearDuplicate(of: photo) }) {
            best.append(photo)
        }
        if best.count < Proposals.seriesMin { return nil }

        let count = min(Proposals.seriesMin + (best.count - Proposals.seriesMin) / 4, Proposals.seriesMax)
        let times = best.map(\.taken.seconds)
        let even = Double(times.max()! - times.min()!) / Double(count - 1)
        var chosen = [best.removeFirst()]
        while chosen.count < count {
            // A good photo counts for more the further it is from the ones already chosen.
            func value(_ photo: PhotoFacts) -> Double {
                let distance = chosen.map { abs($0.taken.seconds - photo.taken.seconds) }.min()!
                return photo.rank + (even > 0 ? 0.5 * min(Double(distance) / even, 1) : 0)
            }
            let values = best.map(value)
            chosen.append(best.remove(at: values.firstIndex(of: values.max()!)!))
        }
        return chosen.sorted(by: PhotoFacts.byTime)
    }

    /// A group is offered once. What the user left out then isn't offered as a new series.
    private static func offer(_ kind: Suggestion.Kind, _ group: [PhotoFacts]) -> FoundSeries? {
        if group.contains(where: \.wasInSeries) { return nil }
        let free = group.filter { !$0.isUnavailable }
        return free.count >= Proposals.seriesMin ? FoundSeries(kind: kind, photos: free) : nil
    }

    private static func trips(_ sorted: [PhotoFacts]) -> [[PhotoFacts]] {
        guard let home = home(sorted) else { return [] }
        var groups: [[PhotoFacts]] = []
        var previous: PhotoFacts?
        for photo in sorted {
            guard let place = photo.place else { continue }
            guard kilometres(place, home) > Proposals.awayKilometres else {
                previous = nil
                continue
            }
            if let previous, photo.taken.seconds - previous.taken.seconds <= Int64(Proposals.tripGapHours) * hour {
                groups[groups.count - 1].append(photo)
            } else {
                groups.append([photo])
            }
            previous = photo
        }
        return groups.filter { $0.last!.taken.seconds - $0.first!.taken.seconds <= Int64(Proposals.tripMaxDays) * day }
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
        return groups.filter { $0.count >= Proposals.eventMinPhotos }
    }

    private static func continues(_ group: [PhotoFacts], with photo: PhotoFacts) -> Bool {
        if photo.taken.seconds - group.last!.taken.seconds > Int64(Proposals.eventGapHours) * hour { return false }
        if photo.taken.seconds - group.first!.taken.seconds > Int64(Proposals.eventMaxHours) * hour { return false }
        guard let start = group.lazy.compactMap(\.place).first, let place = photo.place else { return true }
        return kilometres(start, place) <= Proposals.eventKilometres
    }
}
