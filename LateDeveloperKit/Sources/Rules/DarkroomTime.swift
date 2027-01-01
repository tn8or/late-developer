/// How long the user gets with one find before the next. He works ahead whenever there is power, but what is ready
/// is only brought out when he feels like it: most often the next day. Taking photos helps.
public enum DarkroomTime {
    public enum Mood: String, Sendable {
        case ordinary
        /// Skips today.
        case lazy
        /// Brings another the same day.
        case good
        /// The user has filled a roll of film, so he brings another the same day.
        case film
    }

    public struct Next: Equatable, Sendable {
        public var suggestion: Suggestion
        /// When it may be shown, in seconds since 1970. Now, or later.
        public var opens: Int64
        /// Why it is then.
        public var mood = Mood.ordinary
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
    /// `film` is from the function of that name. `taken` is when the first photo was taken, in seconds since 1970.
    /// One that `waits` for names only comes if there is no other.
    public static func next(_ suggestions: [Suggestion], now: Moment, film: Int, waits: (Suggestion) -> Bool = { _ in false }, taken: (Suggestion) -> Int64?) -> Next? {
        let queue = queue(suggestions, now: now, waits: waits, taken: taken)
        // Nobody waits for what they asked for themselves.
        if let asked = queue.last(where: { $0.kind == .asked }) { return Next(suggestion: asked, opens: now.seconds) }
        let (opens, mood) = timing(suggestions, now: now, film: film)
        return queue.first.map { Next(suggestion: $0, opens: opens, mood: mood) }
    }

    /// What hangs up to dry while the user waits, the next one first. Empty when nobody has to wait.
    /// Each is a day clearer than the one behind it, so it goes on from there when the first is taken down.
    public static func line(_ suggestions: [Suggestion], now: Moment, film: Int, waits: (Suggestion) -> Bool = { _ in false }, taken: (Suggestion) -> Int64?) -> [Hanging] {
        guard let opens = next(suggestions, now: now, film: film, waits: waits, taken: taken)?.opens, opens > now.seconds,
              let shown = lastShown(suggestions, now: now)?.at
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

    /// How many photos the user has taken since the last find was shown. `photos` is when each in the library was taken,
    /// without screenshots. A burst counts as one.
    public static func film(_ suggestions: [Suggestion], now: Moment, photos: [Int64]) -> Int {
        guard let shown = lastShown(suggestions, now: now)?.at else { return 0 }
        var count = 0, last = Int64.min
        for time in photos.filter({ $0 > shown && $0 <= now.seconds }).sorted() {
            if count == 0 || time - last > Int64(Proposals.burstSeconds) { count += 1 }
            last = time
        }
        return count
    }

    /// Normally the next day, and not right after a late evening.
    private static func timing(_ suggestions: [Suggestion], now: Moment, film: Int) -> (Int64, Mood) {
        guard let (shown, id) = lastShown(suggestions, now: now) else { return (now.seconds, .ordinary) }
        let last = Moment(seconds: shown, offset: now.offset)
        let tomorrow = shown - last.secondOfDay + day, rested = shown + Int64(Proposals.darkroomHours) * hour
        let thatDay = suggestions.count { find in
            find.kind != .asked && find.shownAt.map { $0 <= now.seconds && Moment(seconds: $0, offset: now.offset).day == last.day } ?? false
        }
        let rolled = mood(after: id), isFull = film >= Proposals.filmPhotos
        if isFull || rolled == .good, thatDay < Proposals.findsADay {
            return (max(now.seconds, shown + Int64(Proposals.soonHours) * hour), isFull ? .film : .good)
        }
        if rolled == .lazy, film < Proposals.filmWakes {
            // Nobody can tell until the day he would have come.
            return (max(now.seconds, tomorrow + day, rested), now.day > last.day ? .lazy : .ordinary)
        }
        return (max(now.seconds, tomorrow, rested), .ordinary)
    }

    /// Rolled from the find that was shown last, so it is the same every time, and on all of the user's devices.
    private static func mood(after id: String) -> Mood {
        var random = SeededRandom(seed: id.utf8.reduce(0xcbf2_9ce4_8422_2325) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 })   // FNV-1a
        let roll = random.nextDouble()
        if roll < Proposals.moodGood { return .good }
        return roll < Proposals.moodGood + Proposals.moodLazy ? .lazy : .ordinary
    }

    /// A clock that was set back must not keep him waiting.
    private static func lastShown(_ suggestions: [Suggestion], now: Moment) -> (at: Int64, id: String)? {
        suggestions.filter { $0.kind != .asked }.compactMap { find in find.shownAt.map { (at: $0, id: find.id) } }
            .filter { $0.at <= now.seconds }.max { ($0.at, $0.id) < ($1.at, $1.id) }
    }

    /// When he chose the latest of those the user has seen. Not when it was seen, as photos may have been taken in between.
    private static func lastChoice(_ suggestions: [Suggestion]) -> Int64? {
        suggestions.filter { $0.kind != .asked && $0.shownAt != nil }.map(\.createdAt).max()
    }
}
