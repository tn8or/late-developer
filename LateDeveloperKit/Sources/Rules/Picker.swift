public enum Reason: String, CaseIterable, Sendable {
    case best, earlierYear, wildCard

    var share: Double {
        switch self {
        case .best: 0.6
        case .earlierYear: 0.25
        case .wildCard: 0.15
        }
    }
}

public struct Pick: Equatable, Sendable {
    public var photo: String
    public var reason: Reason
}

/// What to develop next: one photo, or a series in the order it was taken.
public struct Plan: Equatable, Sendable {
    public var kind: Suggestion.Kind
    public var photos: [String]
    /// The whole series. A platform that can look closer at it may choose again, with `SeriesFinder.choose`.
    public var from: [PhotoFacts] = []
}

public enum Picker {
    /// Nil if nothing is left. `since` is from `DarkroomTime.newSince`: a photo taken after it comes first.
    public static func next(_ photos: [PhotoFacts], now: Moment, since: Int64? = nil, taste: Taste, random: inout SeededRandom) -> Plan? {
        if let since, let new = new(photos, since: since, now: now) { return Plan(kind: .single, photos: [new.photo]) }
        if random.nextDouble() < seriesShare(taste), let plan = series(photos, now: now, random: &random) { return plan }
        return single(photos, now: now, taste: taste, random: &random).map { Plan(kind: .single, photos: [$0.photo]) }
    }

    /// The best photo taken since then, or nil if there is none worth showing.
    public static func new(_ photos: [PhotoFacts], since: Int64, now: Moment) -> Pick? {
        photos.filter {
            $0.isPhotograph && !$0.isUnavailable && $0.isSeen && $0.rank >= fair && $0.taken.seconds > since && $0.taken.seconds <= now.seconds
        }
        .min(by: PhotoFacts.byRank).map { Pick(photo: $0.id, reason: .best) }
    }

    private static let fair = 0.3

    /// One of the three best series. A trip counts for a little more than the rest.
    private static func series(_ photos: [PhotoFacts], now: Moment, random: inout SeededRandom) -> Plan? {
        let choices = SeriesFinder.find(photos, now: now).compactMap { found in
            SeriesFinder.choose(found.photos).map { chosen in
                let rank = chosen.map(\.rank).reduce(0, +) / Double(chosen.count) + (found.kind == .trip ? 0.2 : 0)
                return (rank: rank, plan: Plan(kind: found.kind, photos: chosen.map(\.id), from: found.photos))
            }
        }
        let best = choices.sorted { $0.rank > $1.rank }.prefix(3)
        return best.isEmpty ? nil : best[random.nextIndex(best.count)].plan
    }

    /// How often the next suggestion should be a series: even to begin with, then towards what is kept.
    public static func seriesShare(_ taste: Taste) -> Double {
        let series = taste.share("kind.series", base: 0.5)
        return series / (series + taste.share("kind.single", base: 0.5))
    }

    /// Picks one photo, or nil if nothing is left.
    public static func single(_ photos: [PhotoFacts], now: Moment, taste: Taste, random: inout SeededRandom) -> Pick? {
        let candidates = photos.filter { $0.isPhotograph && !$0.isUnavailable && $0.isSeen }.sorted(by: PhotoFacts.byRank)
        if candidates.isEmpty { return nil }
        let fair = candidates.filter { $0.rank >= Self.fair }

        let shares = Reason.allCases.map { taste.share("reason.\($0.rawValue)", base: $0.share) }
        var left = random.nextDouble() * shares.reduce(0, +)
        let wanted = zip(Reason.allCases, shares).first { left -= $0.1; return left < 0 }?.0 ?? .best

        let pool: [PhotoFacts] = switch wanted {
        case .best: []
        case .earlierYear: top(fair.filter { $0.taken.isSameWeekEarlier(than: now) })
        case .wildCard: fair.filter { now.seconds - $0.taken.seconds > 365 * day }
        }
        // Nothing fits the reason: take one of the best instead, and say so.
        let (from, reason) = pool.isEmpty ? (top(candidates), .best) : (pool, wanted)
        return Pick(photo: from[random.nextIndex(from.count)].id, reason: reason)
    }

    /// The best tenth, at least one.
    private static func top(_ sorted: [PhotoFacts]) -> [PhotoFacts] { Array(sorted.prefix((sorted.count + 9) / 10)) }
}
