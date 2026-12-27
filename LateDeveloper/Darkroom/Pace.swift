import Foundation
import Rules

/// How eager Dodge is to work ahead. When a find is shown is the same everywhere, see `DarkroomTime`.
/// The shared rules are made for phones, which never know when they get time again, so they keep a stock. A Mac on power always has time, and without a brake there would be something new at every unlock.
struct Pace: Equatable, Sendable {
    /// New suggestions in one day, however many are answered.
    var newPerDay = Int.max
    /// Waiting to be seen. If nobody looks, he stops making more.
    var maxWaiting = Proposals.maxWaiting
    /// He looks through the library for `turn` seconds at a time, and starts the next turn `every` seconds after the last.
    var turn = TimeInterval.infinity
    var every = TimeInterval.infinity

    static let phone = Pace()
    static let mac = Pace(newPerDay: 1, maxWaiting: 3, turn: 5 * 60, every: 30 * 60)

    #if os(macOS)
    static let here = mac
    #else
    static let here = phone
    #endif

    /// What the user asked for themselves doesn't count.
    func hasRoom(in suggestions: [Suggestion], today: Int64, day: (Int64) -> Int64) -> Bool {
        guard Suggestion.hasRoom(in: suggestions) else { return false }
        let found = suggestions.filter { $0.kind != .asked }
        return found.count { $0.state == .waiting } < maxWaiting && found.count { day($0.createdAt) == today } < newPerDay
    }
}
