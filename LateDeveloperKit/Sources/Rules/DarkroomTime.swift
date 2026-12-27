/// How long the user gets with one find before the next. He works ahead whenever there is power,
/// but what is ready is only brought out once a day.
public enum DarkroomTime {
    public struct Next: Equatable, Sendable {
        public var suggestion: Suggestion
        /// When it may be shown, in seconds since 1970. Now, or later.
        public var opens: Int64
    }

    /// The find to bring out next, and when. Nil if nothing is ready. Leaves out what was shown already.
    /// `taken` is when the first photo was taken, in seconds since 1970.
    public static func next(_ suggestions: [Suggestion], now: Moment, taken: (Suggestion) -> Int64?) -> Next? {
        let ready = suggestions.filter { $0.isReady(now: now.seconds) }.sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
        // Nobody waits for what they asked for themselves.
        if let asked = ready.last(where: { $0.kind == .asked }) { return Next(suggestion: asked, opens: now.seconds) }
        let opens = opens(suggestions, now: now)
        let since = lastChoice(suggestions) ?? .max
        // The one with new photos, or the one that has waited the longest.
        return (ready.first { (taken($0) ?? .min) > since } ?? ready.first).map { Next(suggestion: $0, opens: opens) }
    }

    /// He starts from the photos taken after this. Nil if one of those is waiting already, or he has never shown anything.
    public static func newSince(_ suggestions: [Suggestion], taken: (Suggestion) -> Int64?) -> Int64? {
        guard let since = lastChoice(suggestions) else { return nil }
        let hasNew = suggestions.contains { $0.state == .waiting && $0.kind != .asked && (taken($0) ?? .min) > since }
        return hasNew ? nil : since
    }

    /// The next day, and not right after a late evening.
    private static func opens(_ suggestions: [Suggestion], now: Moment) -> Int64 {
        // A clock that was set back must not keep him waiting.
        let shown = suggestions.filter { $0.kind != .asked }.compactMap(\.shownAt).filter { $0 <= now.seconds }.max()
        guard let shown else { return now.seconds }
        let last = Moment(seconds: shown, offset: now.offset)
        return max(now.seconds, shown - last.secondOfDay + day, shown + Int64(Proposals.darkroomHours) * hour)
    }

    /// When he chose the latest of those the user has seen. Not when it was seen, as photos may have been taken in between.
    private static func lastChoice(_ suggestions: [Suggestion]) -> Int64? {
        suggestions.filter { $0.kind != .asked && $0.shownAt != nil }.map(\.createdAt).max()
    }
}
