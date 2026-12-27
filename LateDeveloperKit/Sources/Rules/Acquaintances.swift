/// One face or one animal in one photo.
public struct Sighting: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case person, animal }

    public let id: String
    public let photo: String
    public let kind: Kind
    /// Those that look like the same one. Nil when it is too uncertain to say.
    public var group: String?

    public init(id: String, photo: String, kind: Kind, group: String?) {
        self.id = id
        self.photo = photo
        self.kind = kind
        self.group = group
    }
}

/// A person or an animal the user has named. The same one can look like several groups: children grow, and it gets dark.
public struct Someone: Codable, Equatable, Sendable {
    public let id: String
    public let kind: Sighting.Kind
    public var name: String
    public fileprivate(set) var groups: Set<String>
    /// "Don't show me this one."
    public var isHidden = false
}

/// Everyone the app has seen, and who the user says they are. It stays on the device and is never synced.
public struct Acquaintances: Codable, Equatable, Sendable {
    /// Nothing is looked at, grouped or prepared before the user has said yes.
    public private(set) var isOn = false
    public private(set) var sightings: [Sighting] = []
    public private(set) var known: [Someone] = []
    /// Per sighting, the ones the user says it isn't.
    private var wrong: [String: Set<String>] = [:]
    /// Per group, the day it may be asked about again.
    private var askFrom: [String: Int64] = [:]

    /// A day nobody will see.
    private static let never: Int64 = 1_000_000_000

    public init() {}

    /// The user said yes.
    public mutating func turnOn() { isOn = true }

    /// Every face, group and name is gone at once.
    public mutating func turnOff() { self = Acquaintances() }

    // What the app sees

    public mutating func add(_ sighting: Sighting) {
        guard isOn else { return }
        sightings.removeAll { $0.id == sighting.id }
        sightings.append(sighting)
    }

    public mutating func remove(photo: String) {
        for sighting in sightings where sighting.photo == photo { wrong[sighting.id] = nil }
        sightings.removeAll { $0.photo == photo }
    }

    /// Groups can get new ids when they are made again. A new group belongs to whoever most of it belonged to before.
    public mutating func regroup(_ groups: [String: String], kind: Sighting.Kind) {
        let mine = sightings.filter { $0.kind == kind }
        let old = Set(mine.compactMap(\.group))
        var members: [String: [Sighting]] = [:]
        for sighting in mine { if let group = groups[sighting.id] { members[group, default: []].append(sighting) } }
        var owners: [String: String] = [:], days: [String: Int64] = [:]
        for (group, members) in members {
            owners[group] = Self.most(members.map { who($0.id)?.id })
            days[group] = Self.most(members.map { $0.group.flatMap { askFrom[$0] } })
        }
        for i in sightings.indices where sightings[i].kind == kind { sightings[i].group = groups[sightings[i].id] }
        for i in known.indices where known[i].kind == kind {
            known[i].groups = Set(owners.filter { $0.value == known[i].id }.keys)
        }
        askFrom = askFrom.filter { !old.contains($0.key) }.merging(days) { $1 }
    }

    /// The value more than half of them share.
    private static func most<T: Hashable>(_ values: [T?]) -> T? {
        let counts = Dictionary(values.compactMap { $0 }.map { ($0, 1) }, uniquingKeysWith: +)
        return counts.first { $0.value * 2 > values.count }?.key
    }

    // What the user says

    public mutating func name(group: String, _ name: String, id: String) {
        guard let kind = sightings.first(where: { $0.group == group })?.kind else { return }
        leave(group: group)
        known.append(Someone(id: id, kind: kind, name: name, groups: [group]))
    }

    /// "You know them already."
    public mutating func join(group: String, to id: String) {
        guard let i = known.firstIndex(where: { $0.id == id }), sightings.contains(where: { $0.group == group && $0.kind == known[i].kind }) else { return }
        leave(group: group)
        known[i].groups.insert(group)
    }

    /// Undoes `join`.
    public mutating func leave(group: String) {
        for i in known.indices { known[i].groups.remove(group) }
    }

    public mutating func rename(_ id: String, to name: String) { change(id) { $0.name = name } }
    public mutating func hide(_ id: String, _ hidden: Bool) { change(id) { $0.isHidden = hidden } }

    private mutating func change(_ id: String, _ change: (inout Someone) -> Void) {
        if let i = known.firstIndex(where: { $0.id == id }) { change(&known[i]) }
    }

    /// "That's not them."
    public mutating func notThem(sighting: String, _ id: String) { wrong[sighting, default: []].insert(id) }

    /// Drops the name. The group can be asked about again, unless `never`.
    public mutating func forget(_ id: String, never: Bool = false) {
        guard let someone = known.first(where: { $0.id == id }) else { return }
        known.removeAll { $0.id == id }
        for key in wrong.keys { wrong[key]?.remove(id) }
        wrong = wrong.filter { !$0.value.isEmpty }
        for group in someone.groups { askFrom[group] = never ? Self.never : nil }
    }

    public mutating func notNow(group: String, today: Int64) { askFrom[group] = today + Int64(Proposals.askAgainDays) }
    public mutating func neverAsk(group: String) { askFrom[group] = Self.never }

    // What follows from it

    /// Nil when the user hasn't named them, or has said it isn't them.
    public func who(_ sighting: String) -> Someone? {
        guard let group = sightings.first(where: { $0.id == sighting })?.group else { return nil }
        return known.first { $0.groups.contains(group) && !(wrong[sighting]?.contains($0.id) ?? false) }
    }

    /// The largest group nobody has named, once it is seen in enough photos.
    public func toAskAbout(today: Int64) -> String? {
        let named = known.reduce(into: Set<String>()) { $0.formUnion($1.groups) }
        var photos: [String: Set<String>] = [:]
        for sighting in sightings { if let group = sighting.group { photos[group, default: []].insert(sighting.photo) } }
        return photos
            .filter { !named.contains($0.key) && $0.value.count >= Proposals.askAfterPhotos && (askFrom[$0.key] ?? today) <= today }
            .min { ($1.value.count, $0.key) < ($0.value.count, $1.key) }?.key
    }

    /// The ones to choose between after "you know them already".
    public func choices(for group: String) -> [Someone] {
        let kind = sightings.first { $0.group == group }?.kind
        return known.filter { $0.kind == kind }.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
    }

    /// Who a series is "with": named, and in at least half of the photos. The one in most photos comes first, and people before animals.
    public func company(in photos: [String]) -> [Someone] {
        let counts = counts(in: Set(photos))
        return known
            .filter { !$0.isHidden && counts[$0.id, default: 0] > 0 && counts[$0.id, default: 0] * 2 >= Set(photos).count }
            .sorted { a, b in
                (a.kind == .person ? 0 : 1, -counts[a.id]!, a.name, a.id) < (b.kind == .person ? 0 : 1, -counts[b.id]!, b.name, b.id)
            }
    }

    /// Photos the app shouldn't suggest, because someone in them is hidden.
    public var hiddenPhotos: Set<String> {
        Set(sightings.filter { who($0.id)?.isHidden == true }.map(\.photo))
    }

    private func counts(in photos: Set<String>) -> [String: Int] {
        var seen: [String: Set<String>] = [:]
        for sighting in sightings where photos.contains(sighting.photo) {
            if let someone = who(sighting.id) { seen[someone.id, default: []].insert(sighting.photo) }
        }
        return seen.mapValues(\.count)
    }
}

/// Finds the group a face or an animal belongs to, from the numbers a model gives for what it looks like.
public enum Likeness {
    public enum Answer: Equatable, Sendable { case group(String), new, unsure }

    /// `groups` holds earlier ones of the same kind, and `owners` the named one each group belongs to.
    /// Unsure when two named ones fit almost equally well. Then the app says nothing.
    public static func find(_ look: [Float], kind: Sighting.Kind, groups: [String: [[Float]]], owners: [String: String]) -> Answer {
        let limit = kind == .person ? Proposals.personAlike : Proposals.animalAlike
        let fits = groups.map { (group: $0.key, alike: alike(look, $0.value)) }
            .filter { $0.alike >= limit }
            .sorted { ($1.alike, $0.group) < ($0.alike, $1.group) }
        guard let best = fits.first else { return .new }
        if let owner = owners[best.group],
           fits.contains(where: { owners[$0.group] != nil && owners[$0.group] != owner && best.alike - $0.alike < Proposals.alikeMargin }) {
            return .unsure
        }
        return .group(best.group)
    }

    /// How much it looks like the three in the group that it looks most like, from -1 to 1.
    static func alike(_ look: [Float], _ group: [[Float]]) -> Double {
        let nearest = group.map { cosine(look, $0) }.sorted(by: >).prefix(3)
        return nearest.isEmpty ? -1 : nearest.reduce(0, +) / Double(nearest.count)
    }

    static func cosine(_ a: [Float], _ b: [Float]) -> Double {
        var both = 0.0, first = 0.0, second = 0.0
        for (x, y) in zip(a, b) {
            both += Double(x) * Double(y)
            first += Double(x) * Double(x)
            second += Double(y) * Double(y)
        }
        return first == 0 || second == 0 ? 0 : both / (first * second).squareRoot()
    }
}
