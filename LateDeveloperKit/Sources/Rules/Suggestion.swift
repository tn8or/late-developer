import Foundation

public struct SuggestedPhoto: Codable, Equatable, Sendable {
    /// An identity that will hold across devices: Apple's cloud identifier, or the app's fingerprint on Android.
    public var photo: String
    /// Nil until it is developed, and again once it is turned down.
    public var recipe: Recipe?
    public var kept: Bool?
}

/// One photo or one series in the buffer. Times are seconds since 1970.
/// Each step gives a new suggestion, or nil if it isn't allowed now.
/// `changedAt` and `device` are for sync, which comes later. Names of people are never stored here.
public struct Suggestion: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case single, trip, event, earlierYear
        /// One photo that the user picked and asked to have developed now.
        case asked

        public var isSeries: Bool { self != .single && self != .asked }
    }

    public enum State: String, Codable, Sendable {
        case waiting, shown
        /// The user said yes, and the full copy isn't saved yet.
        case kept
        case saved, rejected, expired
    }

    /// The stored format. shared-tests/recipes.json pins it down.
    static let currentVersion = 1

    public let id: String
    public var version: Int
    public let kind: Kind
    public internal(set) var state: State
    public internal(set) var photos: [SuggestedPhoto]
    public let createdAt: Int64
    public internal(set) var shownAt: Int64?
    public internal(set) var decidedAt: Int64?
    public internal(set) var changedAt: Int64
    public var device: String
    /// How far the app went, if it was further than classic developing. A string, so a step from a newer version survives.
    public internal(set) var freedom: String?

    public init(id: String, kind: Kind, photos: [String], now: Int64, device: String) {
        self.id = id
        version = Self.currentVersion
        self.kind = kind
        state = .waiting
        self.photos = photos.map { SuggestedPhoto(photo: $0) }
        createdAt = now
        changedAt = now
        self.device = device
    }

    public func encoded() throws -> Data { try JSONEncoder().encode(self) }

    /// Nil if it was written by a newer version of the app, which must then be left as it is.
    public static func decode(_ data: Data) throws -> Suggestion? {
        struct Versioned: Decodable { var version: Int }
        let decoder = JSONDecoder()
        if try decoder.decode(Versioned.self, from: data).version > currentVersion { return nil }
        return try decoder.decode(Suggestion.self, from: data)
    }

    public func developed(_ photo: String, recipe: Recipe, at freedom: Freedom = .classic, now: Int64) -> Suggestion? {
        guard state == .waiting, let index = photos.firstIndex(where: { $0.photo == photo }) else { return nil }
        return changed(now) {
            $0.photos[index].recipe = recipe
            $0.freedom = freedom == .classic ? nil : freedom.rawValue
        }
    }

    /// All developed, or a series that has waited long enough and has at least three.
    public func isReady(now: Int64) -> Bool {
        let done = photos.count { $0.recipe != nil }
        let waitedLong = now - createdAt >= Int64(Proposals.seriesWaitDays) * day
        return state == .waiting && done > 0 && (done == photos.count || waitedLong && done >= Proposals.seriesMin)
    }

    /// Photos that aren't developed by now are dropped from the series.
    public func shown(now: Int64) -> Suggestion? {
        guard isReady(now: now) else { return nil }
        return changed(now) {
            $0.state = .shown
            $0.photos.removeAll { $0.recipe == nil }
            $0.shownAt = now
        }
    }

    /// Undoes the crop of a photo that is being looked at, or puts it back. The rest of the recipe stays, and there is no extra time to answer.
    public func cropped(_ photo: String, to crop: Crop?, now: Int64) -> Suggestion? {
        guard state == .shown, let index = photos.firstIndex(where: { $0.photo == photo && $0.recipe != nil }) else { return nil }
        return changed(now) { $0.photos[index].recipe?.crop = crop }
    }

    /// Notes which photos of a series are kept so far, so their copies can be made before the rest has an answer.
    public func keeping(_ keep: Set<String>, now: Int64) -> Suggestion? {
        guard state == .shown else { return nil }
        return changed(now) {
            for index in photos.indices { $0.photos[index].kept = keep.contains(photos[index].photo) ? true : nil }
        }
    }

    /// Keeps all, some or none of the photos. What isn't kept is stored as a decision only.
    public func decided(keep: Set<String>, now: Int64) -> Suggestion? {
        guard state == .shown else { return nil }
        return changed(now) {
            $0.photos = photos.map {
                keep.contains($0.photo)
                    ? SuggestedPhoto(photo: $0.photo, recipe: $0.recipe, kept: true) : SuggestedPhoto(photo: $0.photo, kept: false)
            }
            $0.state = $0.photos.contains { $0.kept == true } ? .kept : .rejected
            $0.decidedAt = now
        }
    }

    public func saved(now: Int64) -> Suggestion? {
        state == .kept ? changed(now) { $0.state = .saved } : nil
    }

    /// Takes back a rejection. The photos are then developed again.
    public func undone(now: Int64) -> Suggestion? {
        guard state == .rejected, now - (decidedAt ?? 0) <= Int64(Proposals.undoDays) * day else { return nil }
        return changed(now) {
            $0.state = .waiting
            $0.photos = photos.map { SuggestedPhoto(photo: $0.photo) }
            $0.shownAt = nil
            $0.decidedAt = nil
        }
    }

    /// Nobody answered. In a series the photos that were kept stay kept, and the rest are let go.
    public func expired(now: Int64) -> Suggestion? {
        guard state == .shown, now - (shownAt ?? now) >= Int64(Proposals.expireDays) * day else { return nil }
        let keep = Set(photos.filter { $0.kept == true }.map(\.photo))
        if !keep.isEmpty { return decided(keep: keep, now: now) }
        return changed(now) {
            $0.state = .expired
            $0.photos = photos.map { SuggestedPhoto(photo: $0.photo) }
            $0.decidedAt = now
        }
    }

    /// A year after nobody answered, or when the user has changed how far the app may go.
    /// `isClearlyDifferent` is whether the photo would look clearly different there: nobody wants to turn down the same picture twice.
    /// It comes back as a new suggestion, so a copy that is already saved is left alone.
    public func maySuggestAgain(now: Int64, at freedom: Freedom = .classic, isClearlyDifferent: Bool = false) -> Bool {
        if state == .expired && now - (decidedAt ?? now) >= Int64(Proposals.returnDays) * day { return true }
        let isOver = state == .saved || state == .rejected || state == .expired
        return isOver && isClearlyDifferent && freedom.rawValue != self.freedom ?? Freedom.classic.rawValue
    }

    /// Whether a trip or an event may have the photo too. Otherwise a trip would lose the best photo of each day that was shown on its own.
    /// Not if it was turned down, or is still waiting for an answer.
    public var mayJoinSeries: Bool { !kind.isSeries && (state == .kept || state == .saved || state == .expired) }

    /// What the user asked for takes no room from what the app finds.
    public static func hasRoom(in suggestions: [Suggestion]) -> Bool {
        suggestions.count { $0.state == .waiting && $0.kind != .asked } < Proposals.maxWaiting
    }

    /// Without a photo that shouldn't be shown after all. Nil if it is the last one, or the user has seen the suggestion.
    public func without(_ photo: String, now: Int64) -> Suggestion? {
        guard state == .waiting, photos.contains(where: { $0.photo != photo }) else { return nil }
        return changed(now) { $0.photos.removeAll { $0.photo == photo } }
    }

    private func changed(_ now: Int64, _ change: (inout Suggestion) -> Void) -> Suggestion {
        var next = self
        change(&next)
        next.changedAt = now
        return next
    }
}
