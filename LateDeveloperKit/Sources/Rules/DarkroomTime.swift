/// How long the user gets with one find before the next. He works ahead whenever there is power,
/// but what is ready is only brought out once a day.
public enum DarkroomTime {
    public struct Next: Equatable, Sendable {
        public var suggestion: Suggestion
        /// When it may be shown, in seconds since 1970. Now, or later.
        public var opens: Int64
    }

    /// One on the drying line.
    public struct Hanging: Equatable, Sendable {
        public var suggestion: Suggestion
        /// From 0, too dark to make out, to 1, developed.
        public var clarity: Double
    }

    /// The most on the line.
    private static let onTheLine = 3

    /// The find to bring out next, and when. Nil if nothing is ready. Leaves out what was shown already.
    /// `taken` is when the first photo was taken, in seconds since 1970. One that `waits` for names only comes if there is no other.
    public static func next(_ suggestions: [Suggestion], now: Moment, waits: (Suggestion) -> Bool = { _ in false }, taken: (Suggestion) -> Int64?) -> Next? {
        let queue = queue(suggestions, now: now, waits: waits, taken: taken)
        // Nobody waits for what they asked for themselves.
        if let asked = queue.last(where: { $0.kind == .asked }) { return Next(suggestion: asked, opens: now.seconds) }
        return queue.first.map { Next(suggestion: $0, opens: opens(suggestions, now: now)) }
    }

    /// What hangs up to dry while the user waits, the next one first. Empty when nobody has to wait.
    /// Each is a day clearer than the one behind it, so it goes on from there when the first is taken down.
    public static func line(_ suggestions: [Suggestion], now: Moment, waits: (Suggestion) -> Bool = { _ in false }, taken: (Suggestion) -> Int64?) -> [Hanging] {
        guard let opens = next(suggestions, now: now, waits: waits, taken: taken)?.opens, opens > now.seconds,
              let shown = lastShown(suggestions, now: now)
        else { return [] }
        let waited = Double(now.seconds - shown) / Double(opens - shown)
        return queue(suggestions, now: now, waits: waits, taken: taken).prefix(onTheLine).enumerated().map { place, suggestion in
            Hanging(suggestion: suggestion, clarity: (waited + Double(onTheLine - 1 - place)) / Double(onTheLine))
        }
    }

    /// The ones with new photos, and then the others. Those that have waited the longest come first.
    private static func queue(_ suggestions: [Suggestion], now: Moment, waits: (Suggestion) -> Bool, taken: (Suggestion) -> Int64?) -> [Suggestion] {
        let since = lastChoice(suggestions) ?? .max
        let ready = suggestions.filter { $0.isReady(now: now.seconds) }.sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
        let queue = ready.filter { (taken($0) ?? .min) > since } + ready.filter { (taken($0) ?? .min) <= since }
        return queue.filter { !waits($0) } + queue.filter(waits)
    }

    /// He starts from the photos taken after this. Nil if one of those is waiting already, or he has never shown anything.
    public static func newSince(_ suggestions: [Suggestion], taken: (Suggestion) -> Int64?) -> Int64? {
        guard let since = lastChoice(suggestions) else { return nil }
        let hasNew = suggestions.contains { $0.state == .waiting && $0.kind != .asked && (taken($0) ?? .min) > since }
        return hasNew ? nil : since
    }

    /// The next day, and not right after a late evening.
    private static func opens(_ suggestions: [Suggestion], now: Moment) -> Int64 {
        guard let shown = lastShown(suggestions, now: now) else { return now.seconds }
        let last = Moment(seconds: shown, offset: now.offset)
        return max(now.seconds, shown - last.secondOfDay + day, shown + Int64(Proposals.darkroomHours) * hour)
    }

    /// A clock that was set back must not keep him waiting.
    private static func lastShown(_ suggestions: [Suggestion], now: Moment) -> Int64? {
        suggestions.filter { $0.kind != .asked }.compactMap(\.shownAt).filter { $0 <= now.seconds }.max()
    }

    /// When he chose the latest of those the user has seen. Not when it was seen, as photos may have been taken in between.
    private static func lastChoice(_ suggestions: [Suggestion]) -> Int64? {
        suggestions.filter { $0.kind != .asked && $0.shownAt != nil }.map(\.createdAt).max()
    }
}
