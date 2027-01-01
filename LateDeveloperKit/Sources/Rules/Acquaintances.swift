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
    /// Empty for an animal, see `Acquaintances`.
    public fileprivate(set) var groups: Set<String>
    /// "Don't show me this one."
    public var isHidden = false
}

/// Everyone the app has seen, and who the user says they are. It stays on the device and is never synced.
///
/// A name given to one face goes for everyone in the group, also those found later. Animals of the same colour look too
/// much alike for that, so an animal only has a name where the user has said so. Its group is for asking about a few at a time.
public struct Acquaintances: Codable, Equatable, Sendable {
    /// Nothing is looked at, grouped or prepared before the user has said yes.
    public private(set) var isOn = false
    public private(set) var sightings: [Sighting] = []
    public private(set) var known: [Someone] = []
    /// Per sighting, the ones the user says it isn't.
    private var wrong: [String: Set<String>] = [:]
    /// Per animal, the one the user says it is.
    private var told: [String: String] = [:]
    /// Per group, the day it may be asked about again.
    private var askFrom: [String: Int64] = [:]

    /// A day nobody will see.
    private static let never: Int64 = 1_000_000_000
    /// More names than this are quicker to find in the list.
    private static let mostLikely = 3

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
        for sighting in sightings where sighting.photo == photo {
            wrong[sighting.id] = nil
            told[sighting.id] = nil
        }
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
            owners[group] = Self.most(members.map { who($0)?.id })
            days[group] = Self.most(members.map { $0.group.flatMap { askFrom[$0] } })
        }
        for i in sightings.indices where sightings[i].kind == kind { sightings[i].group = groups[sightings[i].id] }
        for i in known.indices where known[i].kind == kind && kind == .person {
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

    /// For animals, `only` are the ones the user agrees to. Without it, all in the group that have no name yet.
    public mutating func name(group: String, _ name: String, id: String, only: Set<String>? = nil) {
        guard let kind = sightings.first(where: { $0.group == group })?.kind else { return }
        // Their photos may be gone, or someone else's name on them. A name nobody has would be left in the list.
        if kind == .animal, !unnamed(in: group).contains(where: { only?.contains($0.id) ?? true }) { return }
        known.append(Someone(id: id, kind: kind, name: name, groups: []))
        join(group: group, to: id, only: only)
    }

    /// "You know them already." `only` as in `name`.
    public mutating func join(group: String, to id: String, only: Set<String>? = nil) {
        guard let i = known.firstIndex(where: { $0.id == id }), sightings.contains(where: { $0.group == group && $0.kind == known[i].kind }) else { return }
        if known[i].kind == .person {
            leave(group: group)
            known[i].groups.insert(group)
        } else {
            let agreed = unnamed(in: group).filter { only?.contains($0.id) ?? true }.map(\.id)
            // What the user corrected stays corrected, unless it is all that is left to agree to.
            let others = agreed.filter { !isWrong($0, id) }
            for sighting in others.isEmpty ? agreed : others {
                told[sighting] = id
                wrong[sighting]?.remove(id)
            }
        }
    }

    /// Undoes `join`, with the same `only`.
    public mutating func leave(group: String, only: Set<String>? = nil) {
        for i in known.indices { known[i].groups.remove(group) }
        for sighting in sightings where sighting.group == group && only?.contains(sighting.id) ?? true { told[sighting.id] = nil }
    }

    public mutating func rename(_ id: String, to name: String) { change(id) { $0.name = name } }
    public mutating func hide(_ id: String, _ hidden: Bool) { change(id) { $0.isHidden = hidden } }

    private mutating func change(_ id: String, _ change: (inout Someone) -> Void) {
        if let i = known.firstIndex(where: { $0.id == id }) { change(&known[i]) }
    }

    /// "That's not them." An animal can be asked about again, but not with that name.
    public mutating func notThem(sighting: String, _ id: String) {
        if told[sighting] == id { told[sighting] = nil }
        wrong[sighting, default: []].insert(id)
    }

    /// Undoes `notThem`.
    public mutating func isThem(sighting: String, _ id: String) {
        guard isWrong(sighting, id), let one = sightings.first(where: { $0.id == sighting }) else { return }
        wrong[sighting]?.remove(id)
        if one.kind == .animal, known.contains(where: { $0.id == id }) { told[sighting] = id }
    }

    private func isWrong(_ sighting: String, _ id: String) -> Bool { wrong[sighting]?.contains(id) ?? false }

    /// Drops the name. The group can be asked about again, unless `never`.
    public mutating func forget(_ id: String, never: Bool = false) {
        guard let someone = known.first(where: { $0.id == id }) else { return }
        let groups = someone.groups.union(sightings.filter { told[$0.id] == id }.compactMap(\.group))
        known.removeAll { $0.id == id }
        told = told.filter { $0.value != id }
        for key in wrong.keys { wrong[key]?.remove(id) }
        wrong = wrong.filter { !$0.value.isEmpty }
        for group in groups { askFrom[group] = never ? Self.never : nil }
    }

    public mutating func notNow(group: String, today: Int64) { askFrom[group] = today + Int64(Proposals.askAgainDays) }
    public mutating func neverAsk(group: String) { askFrom[group] = Self.never }

    // What follows from it

    /// Nil when the user hasn't named them, or has said it isn't them.
    public func who(_ sighting: String) -> Someone? {
        sightings.first { $0.id == sighting }.flatMap(who)
    }

    public func who(_ sighting: Sighting) -> Someone? {
        if sighting.kind == .animal { return told[sighting.id].flatMap { id in known.first { $0.id == id } } }
        guard let group = sighting.group else { return nil }
        return known.first { $0.groups.contains(group) && !isWrong(sighting.id, $0.id) }
    }

    /// The ones in a group that the question "who is this?" is about.
    public func unnamed(in group: String) -> [Sighting] { sightings.filter { $0.group == group && told[$0.id] == nil } }

    /// One of those with a name in a photo. `isCorrected` when the user has just said that it isn't them, and can still undo it.
    public struct Named: Equatable, Sendable {
        public let sighting: String
        public let someone: Someone
        public let isCorrected: Bool
    }

    /// Everyone with a name in a photo, people before animals. `corrected` has the one each sighting was just said not to be.
    public func named(in photo: String, corrected: [String: String] = [:]) -> [Named] {
        sightings.filter { $0.photo == photo }.compactMap { sighting in
            if let id = corrected[sighting.id], isWrong(sighting.id, id), let someone = known.first(where: { $0.id == id }) {
                return Named(sighting: sighting.id, someone: someone, isCorrected: true)
            }
            return who(sighting).map { Named(sighting: sighting.id, someone: $0, isCorrected: false) }
        }
        .sorted { a, b in
            (a.someone.kind == .person ? 0 : 1, a.someone.name, a.sighting) < (b.someone.kind == .person ? 0 : 1, b.someone.name, b.sighting)
        }
    }

    /// One of those without a name in a photo. `likely` are the names an animal probably has.
    public struct Stranger: Equatable, Sendable {
        public let sighting: String
        public let group: String
        public let likely: [Someone]
    }

    /// Those in a photo the user can say who are, right there: seen in enough photos, or like an animal with a name.
    /// Not those that should never be asked about, and not the ones that were `corrected` just now.
    public func strangers(in photo: String, corrected: [String: String] = [:]) -> [Stranger] {
        let here = sightings.filter { $0.photo == photo && corrected[$0.id] == nil && who($0) == nil }
        if here.isEmpty { return [] }
        let often = Set(mayAskAbout(today: 0))
        return here.sorted { ($0.kind == .person ? 0 : 1, $0.id) < ($1.kind == .person ? 0 : 1, $1.id) }.compactMap { sighting in
            guard let group = sighting.group, askFrom[group] != Self.never else { return nil }
            let likely = likely(for: group).filter { !isWrong(sighting.id, $0.id) }
            return often.contains(group) || !likely.isEmpty ? Stranger(sighting: sighting.id, group: group, likely: likely) : nil
        }
    }

    /// The names an animal probably has: those of others in its group, the most used first. Not one the user has said no to for all that are left.
    public func likely(for group: String) -> [Someone] {
        let left = unnamed(in: group)
        let counts = Dictionary(sightings.filter { $0.group == group }.compactMap { told[$0.id] }.map { ($0, 1) }, uniquingKeysWith: +)
        return Array(known.filter { someone in counts[someone.id] != nil && !(!left.isEmpty && left.allSatisfy { isWrong($0.id, someone.id) }) }
            .sorted { (-counts[$0.id]!, $0.name, $0.id) < (-counts[$1.id]!, $1.name, $1.id) }.prefix(Self.mostLikely))
    }

    /// The groups nobody has named, once they are seen in enough photos. The one in most photos comes first, and a few are enough.
    /// `byItself` the app waits after a "not now", and only asks about an animal when it has a name to suggest.
    /// The rest is left until the user looks.
    public func toAskAbout(today: Int64, byItself: Bool = false) -> [String] {
        Array(mayAskAbout(today: today, byItself: byItself).prefix(Proposals.askAtOnce))
    }

    /// All of them, also those there isn't time for today.
    public func mayAskAbout(today: Int64, byItself: Bool = false) -> [String] {
        let named = known.reduce(into: Set<String>()) { $0.formUnion($1.groups) }
        var photos: [String: Set<String>] = [:]
        for sighting in sightings where told[sighting.id] == nil { if let group = sighting.group { photos[group, default: []].insert(sighting.photo) } }
        return photos
            .filter { !named.contains($0.key) && $0.value.count >= Proposals.askAfterPhotos && (askFrom[$0.key] ?? 0) <= (byItself ? today : Self.never - 1) }
            .filter { group, _ in !byItself || sightings.contains { $0.group == group && $0.kind == .person } || !likely(for: group).isEmpty }
            .sorted { ($1.value.count, $0.key) < ($0.value.count, $1.key) }.map(\.key)
    }

    // Asking before a find is shown

    /// Those in a find that he hasn't asked about yet. Once is enough, whatever the answer was, so no find waits for good.
    /// Nobody until the first one has a name: in the beginning the user just gets the finds.
    public func unasked(in photos: Set<String>, today: Int64) -> [String] {
        if known.isEmpty { return [] }
        let here = Set(sightings.filter { photos.contains($0.photo) && told[$0.id] == nil }.compactMap(\.group))
        return mayAskAbout(today: today, byItself: true).filter { here.contains($0) && askFrom[$0] == nil }
    }

    /// Whether he has asked by himself today. Every question he asks starts as a "not now".
    public func hasAsked(today: Int64) -> Bool { askFrom.values.contains(today + Int64(Proposals.askAgainDays)) }

    /// Whether a find has to wait for another day, because there are more in it than he may still ask about today.
    public func mustWait(_ photos: Set<String>, today: Int64) -> Bool {
        unasked(in: photos, today: today).count > (hasAsked(today: today) ? 0 : Proposals.askAtOnce)
    }

    /// Who he asks about before he shows the first of these finds. If there is time for more, he goes on with those in the others.
    public func toAskBefore(_ finds: [Set<String>], today: Int64) -> [String] {
        if hasAsked(today: today) { return [] }
        var groups: [String] = []
        for find in finds { groups += unasked(in: find, today: today).filter { !groups.contains($0) } }
        return Array(groups.prefix(Proposals.askAtOnce))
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
        Set(sightings.filter { who($0)?.isHidden == true }.map(\.photo))
    }

    private func counts(in photos: Set<String>) -> [String: Int] {
        var seen: [String: Set<String>] = [:]
        for sighting in sightings where photos.contains(sighting.photo) {
            if let someone = who(sighting) { seen[someone.id, default: []].insert(sighting.photo) }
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
