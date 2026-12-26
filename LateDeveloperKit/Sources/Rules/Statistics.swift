/// What the anonymous statistics say about one photo: rough values, so nothing in them points to a particular photo.
/// The privacy policy lists these fields. Don't add one without changing the policy first.
public struct Edit: Codable, Hashable, Sendable {
    public enum Light: String, Codable, Sendable { case darker, little, some, much }
    public enum Colour: String, Codable, Sendable { case little, some, much }
    public enum Crop: String, Codable, Sendable { case none, little, much, undone }

    public var style: String
    public var light: Light
    public var colour: Colour
    public var crop: Crop
    public var series: Bool
    public var kept: Bool

    /// What a decision on `shown` counts as, one for each photo. `uncropped` are those whose crop the user has undone.
    /// Photos that the user picked say nothing about the app's own choices, so they don't count.
    public static func decided(_ shown: Suggestion, keep: Set<String>, uncropped: Set<String>) -> [Edit] {
        guard shown.state == .shown, shown.kind != .asked else { return [] }
        return shown.photos.compactMap { photo in
            guard let recipe = photo.recipe, let style = StyleName(rawValue: recipe.style.name) else { return nil }
            return Edit(
                style: style.rawValue, light: Light(recipe.balance), colour: Colour(recipe.balance),
                crop: Crop(recipe.crop, isUndone: uncropped.contains(photo.photo)),
                series: shown.kind.isSeries, kept: keep.contains(photo.photo)
            )
        }
    }
}

extension Edit.Light {
    init(_ balance: Balance) {
        self = if balance.exposure <= -0.2 { .darker }
        else if balance.exposure >= 0.45 || balance.shadows >= 0.2 { .much }
        else if balance.exposure >= 0.2 || balance.shadows >= 0.1 { .some }
        else { .little }
    }
}

extension Edit.Colour {
    /// How much of a colour cast was removed.
    init(_ balance: Balance) {
        let change = max(abs(balance.red - 1), abs(balance.blue - 1))
        self = change >= 0.05 ? .much : change >= 0.02 ? .some : .little
    }
}

extension Edit.Crop {
    init(_ crop: Crop?, isUndone: Bool) {
        self = if isUndone { .undone }
        else if let crop { crop.width * crop.height >= 0.8 ? .little : .much }
        else { .none }
    }
}

/// The anonymous statistics: off until the user says yes, and then counted here until they are sent.
/// Each step gives new statistics for the app to store.
public struct Statistics: Codable, Equatable, Sendable {
    /// Nil until the user has answered.
    public private(set) var choice: Bool?
    /// When the first of the waiting ones was counted, in seconds since 1970. Never sent.
    public private(set) var since: Int64?
    public private(set) var edits: [Count]

    /// `count` photos with the same answers.
    public struct Count: Codable, Equatable, Sendable {
        public var edit: Edit
        public var count: Int

        private enum Key: CodingKey { case count }

        init(edit: Edit, count: Int) {
            self.edit = edit
            self.count = count
        }

        public init(from decoder: Decoder) throws {
            edit = try Edit(from: decoder)
            count = try decoder.container(keyedBy: Key.self).decode(Int.self, forKey: .count)
        }

        public func encode(to encoder: Encoder) throws {
            try edit.encode(to: encoder)
            var container = encoder.container(keyedBy: Key.self)
            try container.encode(count, forKey: .count)
        }
    }

    public init() { edits = [] }

    /// Whether to ask now. A no is never asked about again.
    public func shouldAsk(decisions: Int) -> Bool { choice == nil && decisions >= Proposals.statisticsAskAfter }

    /// A no deletes what hasn't been sent.
    public func choosing(_ yes: Bool) -> Statistics {
        var next = yes ? self : Statistics()
        next.choice = yes
        return next
    }

    /// Does nothing unless the user has said yes.
    public func counting(_ new: [Edit], now: Int64) -> Statistics {
        guard choice == true, !new.isEmpty else { return self }
        var next = self
        for edit in new {
            if let index = next.edits.firstIndex(where: { $0.edit == edit }) {
                next.edits[index].count += 1
            } else {
                next.edits.append(Count(edit: edit, count: 1))
            }
        }
        next.since = since ?? now
        return next
    }

    public func isDue(now: Int64) -> Bool {
        guard choice == true, let since else { return false }
        return now - since >= Int64(Proposals.statisticsDays) * day
    }

    /// Takes out what was sent. What has been counted in the meantime waits for the next report.
    public func sent(_ report: Report, now: Int64) -> Statistics {
        var next = self
        next.edits = edits.compactMap { waiting in
            let left = waiting.count - (report.edits.first { $0.edit == waiting.edit }?.count ?? 0)
            return left > 0 ? Count(edit: waiting.edit, count: left) : nil
        }
        next.since = next.edits.isEmpty ? nil : now
        return next
    }
}

/// Exactly what is sent, and all of it.
public struct Report: Codable, Equatable, Sendable {
    public enum Platform: String, Codable, Sendable { case iphone, mac, android }

    public var version = 1
    public var platform: Platform
    /// The app's version, such as "1.2".
    public var app: String
    public var edits: [Statistics.Count]

    public init(_ statistics: Statistics, platform: Platform, app: String) {
        self.platform = platform
        self.app = app
        edits = statistics.edits
    }
}
