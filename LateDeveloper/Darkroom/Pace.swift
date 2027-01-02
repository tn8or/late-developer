import Foundation
import Rules

/// How eager Dodge is to work ahead. When a find is shown is the same everywhere, see `DarkroomTime`.
/// The shared rules are made for phones, which never know when they get time again, so they keep a stock. A Mac on power always has time, and without a brake there would be something new at every unlock.
struct Pace: Equatable, Sendable {
    /// New suggestions in one day, however many are answered.
    var newPerDay = Int.max
    /// Waiting to be seen. If nobody looks, he stops making more, except for one with a photo taken since last time, which goes first.
    var maxWaiting = Proposals.maxWaiting
    /// He looks through the library for `turn` seconds at a time, and starts the next turn `every` seconds after the last.
    var turn = TimeInterval.infinity
    var every = TimeInterval.infinity
    /// Photos he fetches from iCloud in a day to look at. Tommy chose 200, once the log has shown what 50 take (LATE-194).
    var fetchedPerDay = 50

    static let phone = Pace()
    static let mac = Pace(newPerDay: 1, maxWaiting: 3, turn: 5 * 60, every: 30 * 60)

    #if os(macOS)
    static let here = mac
    #else
    static let here = phone
    #endif

    /// What the user asked for themselves doesn't count. `forNew` is for a photo taken since last time. Only one of those waits at a time.
    func hasRoom(in suggestions: [Suggestion], forNew: Bool = false, today: Int64, day: (Int64) -> Int64) -> Bool {
        let found = suggestions.filter { $0.kind != .asked }
        guard found.count(where: { day($0.createdAt) == today }) < newPerDay else { return false }
        return forNew || Suggestion.hasRoom(in: suggestions) && found.count { $0.state == .waiting } < maxWaiting
    }
}
