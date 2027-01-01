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
        /// The groups he asks about after this one, and which one of them all this is.
        var rest: [String] = []
        var number = 1
        /// He asks before he shows a find. These are the groups in it, and `rest` may have others after them.
        var isBefore = false
        var inIt: Set<String> = []

        /// What he says about the photo they are in: that there is one, that there are several in it, or that it comes now.
        enum Hint { case one, several, last }
        var hint: Hint? {
            if !isBefore { return nil }
            if number == 1, inIt.count > 1 { return .several }
            return rest.isEmpty && inIt.contains(group) ? .last : .one
        }

        var count: Int { number + rest.count }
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
    /// The user went to the pages and is still there.
    private var isOpen = false

    /// Those the user has just said no to on the photo being looked at, and who they were.
    private var corrected: [String: String] = [:]

    private var sizes: [String: Double] = [:]
    /// The day he last asked by himself.
    private var askedOn: Int64?
    /// Shows the find he asked about first.
    @ObservationIgnored private var whenAsked: (@MainActor () async -> Void)?
    /// The groups he hasn't come to yet of those he asks about by himself.
    @ObservationIgnored private var stillToAsk: [String] = []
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
        isOpen = true
        await refresh()
        page = .list
    }

    /// The pages are gone from the screen, and no faces are kept in memory.
    @discardableResult
    func close() -> Task<Void, Never>? {
        isOpen = false
        isAsking = false
        page = .list
        portraits = [:]
        guard let then = whenAsked else { return nil }
        whenAsked = nil
        // Closing the questions goes for them all, and then the photo comes anyway.
        let today = today, left = stillToAsk
        return Task {
            if !left.isEmpty { await change { for group in left { $0.notNow(group: group, today: today) } } }
            await then()
        }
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

    /// On to the next one he asks about. False when that was the last, and there is no list to go back to.
    @discardableResult
    func goOn() async -> Bool {
        guard case .met(let who, _, _) = page else { return true }
        return await goOn(from: who)
    }

    @discardableResult
    private func goOn(from who: Who) async -> Bool {
        // The others may have got a name or lost their photos in the meantime.
        let left = all.mayAskAbout(today: today, byItself: who.isOnTheWay)
        guard var next = question(about: who.rest.filter(left.contains), number: who.number + 1, isOnTheWay: who.isOnTheWay) else { return leave(who) }
        next.isBefore = who.isBefore
        next.inIt = who.inIt
        page = .who(next)
        await hasAsked(next)
        return true
    }

    /// Without an answer it is a "not now", or he would come back with the same one tomorrow.
    private func hasAsked(_ who: Who) async {
        let today = today
        stillToAsk = who.rest
        if who.isOnTheWay { await change { $0.notNow(group: who.group, today: today) } }
    }

    // MARK: The questions

    var canAsk: Bool { !all.toAskAbout(today: today).isEmpty }

    private func question(about groups: [String], number: Int = 1, isOnTheWay: Bool) -> Who? {
        groups.first.map { group in
            Who(
                group: group, isOnTheWay: isOnTheWay, faces: largestFirst(all.unnamed(in: group)).prefix(Self.mostAsked).map(\.id),
                rest: Array(groups.dropFirst()), number: number
            )
        }
    }

    /// A few at a time, those in most photos first.
    func ask() { if let who = question(about: all.toAskAbout(today: today), isOnTheWay: false) { page = .who(who) } }

    /// Never more than a few in one day, only about those he hasn't asked about before, and never on top of what the user is doing on the pages.
    func askOnTheWay() async {
        await refresh()
        guard !isOpen, askedOn != today, !all.hasAsked(today: today) else { return }
        let first = await darkroom.toAskBefore().groups
        let groups = first + all.toAskAbout(today: today, byItself: true).filter { !first.contains($0) }
        guard let who = question(about: Array(groups.prefix(Proposals.askAtOnce)), isOnTheWay: true) else { return }
        await ask(who)
    }

    /// Asks who is in a new find before it is shown, and calls `then` when the pages are closed. False if there is nobody to ask about.
    func ask(before find: Suggestion, then: @escaping @MainActor () async -> Void) async -> Bool {
        guard !isOpen, !isAsking, find.state == .waiting, find.kind != .asked else { return false }
        await refresh()
        let (groups, inIt) = await darkroom.toAskBefore(find)
        guard var who = question(about: groups, isOnTheWay: true) else { return false }
        who.isBefore = true
        who.inIt = inIt
        whenAsked = then
        await ask(who)
        return true
    }

    private func ask(_ who: Who) async {
        askedOn = today
        page = .who(who)
        isAsking = true
        await hasAsked(who)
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
        await met(who, id, isNew: true)
    }

    /// One of those he knows, from the likely ones or from the list.
    func join(_ id: String) async {
        let who: Who
        switch page {
        case .who(let asked), .whichOne(let asked): who = asked
        default: return
        }
        await change { $0.join(group: who.group, to: id, only: who.agreed) }
        await met(who, id, isNew: false)
    }

    private func met(_ who: Who, _ id: String, isNew: Bool) async {
        // The last photo of them may just have been deleted.
        if who.agreed.contains(where: { all.who($0)?.id == id }) { page = .met(who, id: id, isNew: isNew) } else { await goOn(from: who) }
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
        await goOn(from: who)
    }

    func neverAsk() async {
        guard case .who(let who) = page else { return }
        await change { $0.neverAsk(group: who.group) }
        await goOn(from: who)
    }

    func rename(_ id: String, to name: String) async {
        if let name = Self.cleaned(name) { await change { $0.rename(id, to: name) } }
    }

    func notThem(_ face: String, _ id: String) async { await change { $0.notThem(sighting: face, id) } }

    // MARK: On a photo he found

    /// The photo by the name it has in the address book. Nil if he may not know who is in it.
    func here(_ photo: String) async -> String? {
        let here = await darkroom.named(photo)
        if here != nil { await refresh() }
        return here
    }

    /// Those with a name in it, also the ones that were just corrected.
    func named(in here: String) -> [Acquaintances.Named] { all.named(in: here, corrected: corrected) }

    /// Those without a name in it that the user can say who are.
    func strangers(in here: String) -> [Acquaintances.Stranger] { all.strangers(in: here, corrected: corrected) }

    /// The user wants to say who someone in the photo is. Afterwards they are back at the photo.
    func ask(about one: Acquaintances.Stranger) {
        guard !isOpen, !isAsking, var who = question(about: [one.group], isOnTheWay: true) else { return }
        // Others that look like an animal with a name may not be the same one, so then it is only about this one.
        let others = one.likely.isEmpty ? who.faces.filter { $0 != one.sighting } : []
        who.faces = Array(([one.sighting] + others).prefix(Self.mostAsked))
        page = .who(who)
        isAsking = true
    }

    /// "That isn't Ida", or it is after all.
    func correct(_ one: Acquaintances.Named) async {
        let face = one.sighting, id = one.someone.id
        if one.isCorrected {
            corrected[face] = nil
            await change { $0.isThem(sighting: face, id) }
        } else {
            corrected[face] = id
            await change { $0.notThem(sighting: face, id) }
        }
    }

    /// The photo is gone from the screen, and what was corrected is final.
    func leavePhoto() {
        corrected = [:]
        if !isOpen, !isAsking { portraits = [:] }
    }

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
