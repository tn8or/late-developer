import CoreGraphics
import Foundation
import Observation
import Rules

/// The people and animals he knows, what he asks about them, and which page of it is open.
@MainActor @Observable
final class PeopleModel {
    /// "Who is this?" The answer only goes for the `faces` that are shown, without those that the user has `leftOut`.
    /// For a person it goes for the whole group.
    struct Who: Equatable {
        var group: String
        /// He asked by himself, and not because the user went to the list.
        var isOnTheWay: Bool
        var faces: [String]
        var leftOut: Set<String> = []

        var agreed: Set<String> { Set(faces).subtracting(leftOut) }
    }

    enum Page: Equatable {
        /// Those he knows, or whether he may get to know them.
        case list
        case who(Who)
        /// "You know them already."
        case whichOne(Who)
        /// Named just now, and it can be undone.
        case met(Who, id: String, isNew: Bool)
        case someone(String)
        /// Before a name is deleted. Without one it is everyone, and he stops looking.
        case forget(String?)
    }

    private(set) var page = Page.list
    private(set) var all = Acquaintances()
    /// Whether the pages are open because he asked by himself.
    var isAsking = false

    private var sizes: [String: Double] = [:]
    /// The day he last asked by himself.
    private var askedOn: Int64?
    @ObservationIgnored private var portraits: [String: CGImage] = [:]
    @ObservationIgnored private let darkroom: Darkroom
    @ObservationIgnored private let book: AddressBook
    @ObservationIgnored private let now: () -> Date

    /// More than this are hard to look through.
    private static let mostAsked = 12

    init?(darkroom: Darkroom, now: @escaping () -> Date = { .now }) {
        guard let book = darkroom.people else { return nil }
        self.darkroom = darkroom
        self.book = book
        self.now = now
    }

    func refresh() async {
        sizes = await book.sizes()
        all = await book.people
    }

    /// Local days since 1970.
    private var today: Int64 {
        Moment(seconds: Int64(now().timeIntervalSince1970), offset: TimeZone.current.secondsFromGMT(for: now())).day
    }

    // MARK: Where the user is

    /// The user went to the pages.
    func open() async {
        await refresh()
        page = .list
    }

    /// The pages are gone from the screen, and no faces are kept in memory.
    func close() {
        isAsking = false
        page = .list
        portraits = [:]
    }

    func show(_ page: Page) { self.page = page }

    /// Back one page. False if there is none.
    func back() -> Bool {
        switch page {
        case .list: return false
        case .who(let who), .met(let who, _, _): return leave(who)
        case .whichOne(let who): page = .who(who)
        case .someone, .forget(nil): page = .list
        case .forget(let id?): page = .someone(id)
        }
        return true
    }

    /// False when he asked by himself, because then there is no list to go back to.
    @discardableResult
    private func leave(_ who: Who) -> Bool {
        if who.isOnTheWay { isAsking = false } else { page = .list }
        return !who.isOnTheWay
    }

    // MARK: The questions

    var canAsk: Bool { all.toAskAbout(today: today) != nil }

    private func question(isOnTheWay: Bool) -> Who? {
        all.toAskAbout(today: today, byItself: isOnTheWay).map { group in
            Who(group: group, isOnTheWay: isOnTheWay, faces: largestFirst(all.unnamed(in: group)).prefix(Self.mostAsked).map(\.id))
        }
    }

    func ask() { if let who = question(isOnTheWay: false) { page = .who(who) } }

    /// Never more than one question a day.
    func askOnTheWay() async {
        await refresh()
        guard askedOn != today, let who = question(isOnTheWay: true) else { return }
        askedOn = today
        page = .who(who)
        isAsking = true
    }

    // MARK: The user's answers

    func turnOn() async {
        try? await book.turnOn()
        await refresh()
    }

    /// "That one isn't the same", or it is after all. There is always one left to ask about.
    func leaveOut(_ face: String) {
        guard case .who(var who) = page else { return }
        if who.leftOut.remove(face) == nil { who.leftOut.insert(face) }
        if !who.agreed.isEmpty { page = .who(who) }
    }

    func name(_ name: String) async {
        guard case .who(let who) = page, let name = Self.cleaned(name) else { return }
        let id = UUID().uuidString
        await change { $0.name(group: who.group, name, id: id, only: who.agreed) }
        met(who, id, isNew: true)
    }

    /// One of those he knows, from the likely ones or from the list.
    func join(_ id: String) async {
        let who: Who
        switch page {
        case .who(let asked), .whichOne(let asked): who = asked
        default: return
        }
        await change { $0.join(group: who.group, to: id, only: who.agreed) }
        met(who, id, isNew: false)
    }

    private func met(_ who: Who, _ id: String, isNew: Bool) {
        // The last photo of them may just have been deleted.
        if who.agreed.contains(where: { all.who($0)?.id == id }) { page = .met(who, id: id, isNew: isNew) } else { leave(who) }
    }

    func undoMeeting() async {
        guard case .met(let who, let id, let isNew) = page else { return }
        await change { if isNew { $0.forget(id) } else { $0.leave(group: who.group, only: who.agreed) } }
        page = .who(who)
    }

    func notNow() async {
        guard case .who(let who) = page else { return }
        let today = today
        await change { $0.notNow(group: who.group, today: today) }
        leave(who)
    }

    func neverAsk() async {
        guard case .who(let who) = page else { return }
        await change { $0.neverAsk(group: who.group) }
        leave(who)
    }

    func rename(_ id: String, to name: String) async {
        if let name = Self.cleaned(name) { await change { $0.rename(id, to: name) } }
    }

    func notThem(_ face: String, _ id: String) async { await change { $0.notThem(sighting: face, id) } }

    func hide(_ id: String, _ isHidden: Bool) async {
        try? await darkroom.hide(id, isHidden)
        await refresh()
    }

    /// Deletes one name, or everything and stops looking. He doesn't ask again right away about the one the user just let go of.
    func forget() async {
        guard case .forget(let id) = page else { return }
        if let id {
            let groups = Set(faces(of: id).compactMap(\.group)), today = today
            await change { all in
                all.forget(id)
                for group in groups { all.notNow(group: group, today: today) }
            }
        } else {
            portraits = [:]
            try? await book.turnOff()
            await refresh()
        }
        page = .list
    }

    private func change(_ step: @Sendable (inout Acquaintances) -> Void) async {
        try? await book.change(step)
        await refresh()
    }

    private static let longestName = 40
    private static func cleaned(_ name: String) -> String? {
        let name = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(longestName))
        return name.isEmpty ? nil : name
    }

    // MARK: What the pages show

    var known: [Someone] { all.known.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }

    func someone(_ id: String) -> Someone? { all.known.first { $0.id == id } }

    /// Everyone the user agrees is them, the largest first.
    func faces(of id: String) -> [Sighting] { largestFirst(all.sightings.filter { all.who($0)?.id == id }) }

    func unnamed(in who: Who) -> [Sighting] { largestFirst(all.unnamed(in: who.group)) }

    /// How many photos they are in.
    func photos(_ faces: [Sighting]) -> Int { Set(faces.map(\.photo)).count }

    func portrait(of face: String) async -> CGImage? {
        if let known = portraits[face] { return known }
        guard let image = await darkroom.portrait(of: face) else { return nil }
        // They may have been deleted while it was opened.
        guard all.sightings.contains(where: { $0.id == face }) else { return nil }
        portraits[face] = image
        return image
    }

    private func largestFirst(_ sightings: [Sighting]) -> [Sighting] {
        sightings.sorted { (sizes[$1.id] ?? 0, $0.id) < (sizes[$0.id] ?? 0, $1.id) }
    }
}
