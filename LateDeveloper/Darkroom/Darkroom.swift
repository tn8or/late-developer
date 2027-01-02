import CoreGraphics
import Foundation
import ImageIO
import Rules

extension Language {
    /// The one the app's other texts are in.
    static var current: Language { Bundle.main.preferredLocalizations.first?.hasPrefix("da") == true ? .danish : .english }
}

/// How Dodge tells about a suggestion: a headline and a line below it.
struct Found: Equatable, Sendable {
    var title: String
    /// How many there are. Empty for a single photo.
    var line: String

    init(kind: Suggestion.Kind, taken: Moment?, now: Moment, count: Int, people: [String] = [], in language: Language = .current, stays: Bool = false) {
        // The line for a photo the user picked says nothing about when it was taken.
        let text = (taken ?? (kind == .asked ? now : nil)).map { Caption.found(kind, taken: $0, now: now, count: count, people: people, in: language, stays: stays) }
        let isDanish = language == .danish
        if !kind.isSeries {
            title = text ?? (isDanish ? "Fandt et billede." : "Found one.")
            line = ""
        } else {
            title = text.flatMap { $0.range(of: ". ", options: .backwards).map { end in text![..<end.lowerBound] + "." } }.map(String.init)
                ?? (isDanish ? "Fandt nogle, der hører sammen." : "Found a few that belong together.")
            line = "\(Caption.number(count, in: language)) \(isDanish ? "billeder" : "of them")."
        }
    }
}

/// Goes from the photo library to finished suggestions in small steps. It can be stopped after any of them,
/// so it doesn't matter how much time iOS gives the app, or in how many pieces.
actor Darkroom {
    enum Step: Equatable {
        case looked(Int), planned, developed, saved, idle
        /// Found out who is in some photos.
        case met
    }

    struct Progress: Equatable, Sendable {
        var looked = 0
        var photos = 0
    }

    /// The app's own darkroom, or nil if its files can't be opened.
    static let shared = try? Darkroom(
        folder: .applicationSupportDirectory.appending(path: "Darkroom"), library: ApplePhotos(), eyes: VisionEyes(), pace: .here,
        mayDownload: connectionIsFree, isOnPower: { await PhoneState.current().onPower }, received: bytesReceived,
        freedom: { .chosen(in: .standard) }, saving: { .chosen(in: .standard) },
        people: AddressBook(folder: .applicationSupportDirectory.appending(path: "People"), recogniser: AppleRecogniser())
    )

    private static let glanceSide = 512
    static let previewSide = 2_048
    /// For a photo that is zoomed in on. Most phone photos are no larger.
    static let closeUpSide = 4_096
    private static let glancesPerStep = 10
    /// Faces in a group are small.
    private static let closerSide = 1_440
    /// Enough of the library to tell a good photo from the rest of it.
    private static let looksBeforePlanning = 300
    private static let readyBeforeLookingOn = 3

    /// Its own thread, because reading, drawing and writing pictures would hold up everything else that is async.
    private let queue = DispatchSerialQueue(label: "dk.latedeveloper.app.darkroom", qos: .utility)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    /// Who is in the photos, by local id, once the user has said yes.
    nonisolated let people: AddressBook?

    private let library: SharedPhotos
    private let eyes: any PhotoEyes
    private let pace: Pace
    private let now: @Sendable () -> Date
    /// Asked before each photo when the app works by itself. What the user is waiting for may always be fetched.
    private let mayDownload: @Sendable () async -> Bool
    /// Asked before he fetches photos that nothing waits for.
    private let isOnPower: @Sendable () async -> Bool
    private let received: @Sendable () -> UInt32
    private let chosenFreedom: @Sendable () -> Freedom
    private let chosenSaving: @Sendable () -> Saving
    /// Whether Photos may ask the user something now. The app must be on screen for that.
    private var mayAsk: @Sendable () async -> Bool = { false }
    /// The suggestion the user is looking at.
    private var openID: String?
    /// Photos that get a copy although the user wants the original edited: it can't be, or they said no when Photos asked.
    private var copyInstead: [String: CopyReason] = [:]
    /// Why photos couldn't be made into edits in this round, for the log.
    private var editProblems: Set<String> = []
    /// Why copies couldn't be saved in this round, for the log.
    private var copyProblems: Set<String> = []
    /// What went wrong in the last round apart from the edits, in words that say nothing about the photos. Nil if nothing did.
    private(set) var roundProblem: String?
    /// Only those of the series he is at, or was at last.
    private var problemsWithThese: Set<String> = []
    private var editing: Task<Set<String>, any Error>?
    private var tellAboutEdit: @Sendable (String, Editing?) async -> Void = { _, _ in }
    /// As it was when this round began.
    private var freedom = Freedom.classic
    private var store: DarkroomStore
    private var random: SeededRandom
    private var isWorking = false
    private var isSending = false
    /// When he last began to look through the library.
    private var turnBegan: Date?
    private var photos: [LibraryPhoto] = [] {
        didSet { taken = Dictionary(photos.map { ($0.id, $0.taken) }) { first, _ in first } }
    }
    private var taken: [String: Date] = [:]
    /// Local ids for the stable ones in the suggestions.
    private var localIDs: [String: String] = [:]
    /// When the photos that were kept have been edited, by local id. Looked up when a round begins.
    private var edited: [String: Date] = [:]
    /// The styles of the photos in a series, by suggestion.
    private var styles: [String: [String: StyleName]] = [:]
    /// Photos that failed in this round. The next round tries again.
    private var failed: Set<String> = []
    /// Kept photos that Photos couldn't make into edits, and when. Each try can take minutes, and a new round begins whenever the user
    /// comes back to the app, so they are left alone for a day or until the user asks.
    private var notEdited: [String: Date] = [:]
    /// When he last tried to look at photos that can't be read, and at those only in iCloud. To ask about thousands takes minutes,
    /// so they are left alone for a day. The store remembers those in iCloud, as iOS may quit the app between two rounds.
    private var unreadableSince: [String: Date] = [:], inCloudSince: [String: Date] = [:]
    /// Suggestions taken away in this round because the user has deleted their photos.
    private var removed = 0
    /// Photos left out in this round because their copies would look the same as the originals.
    private var leftOut = 0
    /// Photos whose video can't be read or fetched, and since when. Each try can take a minute, so they are left alone for a day too,
    /// also if the app is quit.
    private var videoFailedSince: [String: Date] = [:]
    /// Photos he hasn't looked at because they are only in iCloud. They are fetched if a trip or an event needs them,
    /// and a few more every day.
    private var inCloud: Set<String> = []
    /// Those of them that couldn't be fetched in this round either.
    private var notFetched: Set<String> = []
    /// The same from earlier rounds.
    private var hardToFetch: Set<String> = []
    /// How many he has tried to fetch on `fetchDay`.
    private var fetches = 0
    private var fetchDay: Int64 = 0
    /// What he fetched to look at in this round, for the log.
    private var fetched = (photos: 0, seconds: 0.0, bytes: Int64(0))
    /// The rest of a trip or an event, to look at before anything else. Nil when it has to be found out again.
    private var lookFirst: Set<String>?
    private var series: SeriesInProgress?
    /// Photos to look for people and animals in. Nil until this round has got that far.
    private var unmet: [String]?
    /// Photos in finds that were looked at ahead of the others, or couldn't be.
    private var metFirst: Set<String> = []
    /// Whether those still have to be sorted.
    private var isToSort = false
    /// Those that someone the user doesn't want to see is in, by local id.
    private var hidden: Set<String> = []
    /// False once this round has found nothing worth showing among the photos taken since last time.
    private var mayHaveNew = true

    init(
        folder: URL, library: any PhotoLibrary, eyes: any PhotoEyes, pace: Pace = .phone,
        seed: UInt64 = .random(in: .min ... .max), now: @escaping @Sendable () -> Date = { .now },
        mayDownload: @escaping @Sendable () async -> Bool = { true },
        isOnPower: @escaping @Sendable () async -> Bool = { false }, received: @escaping @Sendable () -> UInt32 = { 0 },
        freedom: @escaping @Sendable () -> Freedom = { .classic }, saving: @escaping @Sendable () -> Saving = { .copy }, people: AddressBook? = nil
    ) throws {
        store = try DarkroomStore(folder: folder)
        inCloudSince = store.leftAlone.inCloud
        videoFailedSince = store.leftAlone.videos
        inCloud = Set(inCloudSince.keys)
        hardToFetch = store.leftAlone.notFetched ?? []
        fetches = store.leftAlone.fetches ?? 0
        fetchDay = store.leftAlone.day ?? 0
        self.library = try SharedPhotos(library: library, folder: folder.appending(path: "shared"))
        self.eyes = eyes
        self.pace = pace
        self.now = now
        self.mayDownload = mayDownload
        self.isOnPower = isOnPower
        self.received = received
        chosenFreedom = freedom
        chosenSaving = saving
        self.people = people
        random = SeededRandom(seed: seed)
    }

    var progress: Progress {
        Progress(looked: photos.count { store.surveyed[$0.id] != nil }, photos: photos.count)
    }

    /// Newest first.
    var suggestions: [Suggestion] { store.suggestions.values.sorted { ($0.createdAt, $0.id) > ($1.createdAt, $1.id) } }

    /// The find to bring out next.
    struct Upcoming: Equatable, Sendable {
        var suggestion: Suggestion
        /// Seconds since 1970.
        var opens: Int64
        /// Whether its time has come.
        var isOpen: Bool
        /// Why it is then.
        var mood = DarkroomTime.Mood.ordinary
        /// What hangs up to dry until then, the next one first.
        var line: [DarkroomTime.Hanging] = []
    }

    /// Nil if nothing is ready. Without `asked` it leaves out what the user asked for.
    func upcoming(asked: Bool = true) async -> Upcoming? {
        let waiting = store.suggestions.values.filter { $0.state == .waiting }
        if waiting.isEmpty { return nil }
        if photos.isEmpty { photos = await library.photos() }
        for suggestion in waiting { if let first = suggestion.photos.first { _ = await localID(first.photo) } }
        let all = store.suggestions.values.filter { asked || $0.kind != .asked }
        let time = moment(now())
        let held = Set(await waitingForNames().map(\.id)), waits = { (find: Suggestion) in held.contains(find.id) }
        let exposures = photos.filter { !$0.isScreenshot }.map { Int64($0.taken.timeIntervalSince1970) }
        let film = DarkroomTime.film(all, now: time, photos: exposures)
        return DarkroomTime.next(all, now: time, film: film, waits: waits, taken: whenTaken).map {
            Upcoming(suggestion: $0.suggestion, opens: $0.opens, isOpen: $0.opens <= time.seconds, mood: $0.mood,
                     line: DarkroomTime.line(all, now: time, film: film, waits: waits, taken: whenTaken))
        }
    }

    /// The finds with more new faces than he may still ask about today, oldest first.
    private func waitingForNames() async -> [Suggestion] {
        guard let all = await people?.people, all.isOn, !all.known.isEmpty else { return [] }
        var waiting: [Suggestion] = []
        for find in store.suggestions.values where find.kind != .asked && find.isReady(now: seconds) {
            if await all.mustWait(photosHere(in: find), today: moment(now()).day) { waiting.append(find) }
        }
        return waiting.sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
    }

    /// Who he asks about before he shows `find`, and then those in the finds that wait for names. `inIt` are the ones in `find`.
    func toAskBefore(_ find: Suggestion? = nil) async -> (groups: [String], inIt: Set<String>) {
        guard let all = await people?.people else { return ([], []) }
        let today = moment(now()).day
        var finds: [Set<String>] = [], inIt: Set<String> = []
        if let find {
            finds = [await photosHere(in: find)]
            inIt = Set(all.unasked(in: finds[0], today: today))
        }
        for other in await waitingForNames() where other.id != find?.id { finds.append(await photosHere(in: other)) }
        let groups = all.toAskBefore(finds, today: today)
        return (groups, inIt.intersection(groups))
    }

    /// The photos by the names they have on this device, as in the address book.
    private func photosHere(in find: Suggestion) async -> Set<String> {
        var ids: Set<String> = []
        for photo in find.photos { if let id = await localID(photo.photo) { ids.insert(id) } }
        return ids
    }

    /// A photo in a find by the name it has on this device, as in the address book. Nil if he may not know who is in it.
    func named(_ photo: String) async -> String? {
        guard let people, await people.people.isOn else { return nil }
        return await localID(photo)
    }

    /// Nil if the photo isn't found in the library.
    private func whenTaken(_ suggestion: Suggestion) -> Int64? {
        suggestion.photos.first.flatMap { localIDs[$0.photo] }.flatMap { taken[$0] }.map { Int64($0.timeIntervalSince1970) }
    }

    func preview(of photo: String, in suggestion: Suggestion) -> URL { store.preview(photo, in: suggestion.id) }

    /// The photo as it was, for before and after.
    func before(_ photo: String, side: Int = Darkroom.previewSide) async throws -> CGImage {
        guard let id = await localID(photo) else { throw PhotoLibraryError.missing }
        return try await library.picture(of: id, longestSide: side, mayDownload: true)
    }

    /// The developed photo, drawn from the original so there is something to see when zooming in.
    func closeUp(of photo: String, in id: String) async throws -> CGImage {
        guard let recipe = store.suggestions[id]?.photos.first(where: { $0.photo == photo })?.recipe, let local = await localID(photo)
        else { throw PhotoLibraryError.missing }
        var depth: Depth?
        if recipe.touch?.kind == .bokeh {
            depth = try await self.depth(in: picture(of: local, moment: recipe.moment, mayDownload: true), for: recipe)
        }
        let image = try await picture(of: local, moment: recipe.moment, longestSide: Self.closeUpSide, mayDownload: true)
        try Task.checkCancellation()
        return try await Self.draw(image, recipe, depth)
    }

    /// Away from the darkroom's own thread, which is slow on purpose, because the user is waiting for this one.
    @concurrent private static func draw(_ image: CGImage, _ recipe: Recipe, _ depth: Depth?) async throws -> CGImage {
        try Renderer(Picture(image), recipe, depth: depth).picture().image()
    }

    /// The words for a suggestion, from what is known about its photos.
    /// Others can see a notification, and it can be read on another day, so it has no names and doesn't say "yesterday".
    func found(_ suggestion: Suggestion, inNotification: Bool = false) async -> Found {
        if photos.isEmpty { photos = await library.photos() }
        let developed = suggestion.photos.count { $0.recipe != nil }
        var taken: Date?
        if let first = suggestion.photos.first, let id = await localID(first.photo) { taken = photos.first { $0.id == id }?.taken }
        var company: [String] = []
        if !inNotification, let people {
            var ids: [String] = []
            for photo in suggestion.photos { if let id = await localID(photo.photo) { ids.append(id) } }
            company = await people.people.company(in: ids).map(\.name)
        }
        return Found(
            kind: suggestion.kind, taken: taken.map(moment), now: moment(now()),
            count: developed == 0 ? suggestion.photos.count : developed, people: company, stays: inNotification
        )
    }

    /// When the photos in a suggestion were taken, for those that are found in the library.
    func dates(of suggestion: Suggestion) async -> [String: Date] {
        if photos.isEmpty { photos = await library.photos() }
        var dates: [String: Date] = [:]
        for photo in suggestion.photos { if let id = await localID(photo.photo) { dates[photo.photo] = taken[id] } }
        return dates
    }

    // MARK: Work

    /// Works until there is nothing left to do, the task is cancelled or the phone gets hot. Gives the reason it stopped, for the log.
    @discardableResult
    func work(onlyRound: Bool = false, onStep: @Sendable (Step) async -> Void = { _ in }) async -> String {
        let asked = now()
        // iOS may start a long run while a short one is going on. The long one then takes over when the short one ends.
        while isWorking {
            guard (try? await Task.sleep(for: .seconds(1))) != nil else { return "stopped while another round was going on" }
        }
        let waited = Int(now().timeIntervalSince(asked))
        isWorking = true
        defer { isWorking = false }
        await people?.mayBeStopped(false)
        roundProblem = nil
        copyProblems = []
        var reason: String?, problem: String?
        do {
            try await begin()
            while !Task.isCancelled, ProcessInfo.processInfo.thermalState.rawValue < ProcessInfo.ThermalState.serious.rawValue {
                var step = try await step()
                // Last, because the photos matter most.
                if step == .idle, !onlyRound, try await meet() { step = .met }
                await onStep(step)
                if step == .idle || onlyRound && round.isOver {
                    reason = step == .idle ? whyIdle : "one more round is over"
                    break
                }
            }
        } catch {
            // A file could not be written. Nothing is lost: the next round starts from what is on disk.
            reason = "error " + EditProblem.name(of: error)
            if !(error is CancellationError) { problem = reason }
        }
        remember()
        isHeldUp = reason == nil && !Task.isCancelled || hasMoreToFetchToday
        let problems = [problem, copyAccount].compactMap { $0 }
        roundProblem = problems.isEmpty ? nil : problems.joined(separator: "; ")
        // Also when the time is up, so what was found isn't lost.
        let began = ContinuousClock.now
        if unmet != nil || isToSort { await people?.rest() }
        note("people", since: began)
        isToSort = false
        await leaveOutHidden()
        return account(reason ?? (Task.isCancelled ? "stopped" : "too warm"), waited: waited)
    }

    /// What he couldn't get hold of. Without it he just asks again.
    private func remember() {
        var next = DarkroomStore.LeftAlone(inCloud: inCloudSince, videos: videoFailedSince)
        if !hardToFetch.isEmpty { next.notFetched = hardToFetch }
        if fetches > 0 { (next.fetches, next.day) = (fetches, fetchDay) }
        try? store.note(next)
    }

    /// Whether something was in the way of what he could have done: no Wi-Fi for the photos in iCloud, or a phone that got too warm.
    private(set) var isHeldUp = false

    private var hasMoreToFetchToday: Bool { mayFetchToday > 0 && unseen.contains { isWaitingInICloud($0) && !notFetched.contains($0.id) } }
    private var mayFetchToday: Int { pace.fetchedPerDay - (fetchDay == moment(now()).day ? fetches : 0) }
    private func isWaitingInICloud(_ photo: LibraryPhoto) -> Bool {
        inCloud.contains(photo.id) && store.surveyed[photo.id] == nil && !photo.isScreenshot
    }

    /// Where the time goes in a round that has nothing to do. On a large library that can be a minute.
    private var spent: [String: Duration] = [:]
    private func note(_ part: String, since began: ContinuousClock.Instant) { spent[part, default: .zero] += ContinuousClock.now - began }

    /// For the log. Nil if all of it went fast.
    var slowParts: String? {
        let slow = spent.filter { $0.value >= .seconds(1) }.sorted { $0.value > $1.value }
        return slow.isEmpty ? nil : slow.map { "\($0.key) \($0.value.components.seconds) s" }.joined(separator: ", ")
    }

    /// Why there was nothing more to do.
    private var whyIdle: String {
        if series != nil { return "in the middle of a series" }
        if !hasRoom(forNew: true) { return "has made what he may today" }
        if !hasRoom() { return "enough is waiting" }
        let passed = turnBegan.map { now().timeIntervalSince($0) } ?? 0
        return !unseen.isEmpty && passed >= pace.turn && passed < pace.every ? "resting" : "nothing left"
    }

    /// One line for the log. It never says which photos, where they were taken or who is in them.
    private func account(_ reason: String, waited: Int) -> String {
        let today = moment(now()).day
        let made = suggestions.reversed().filter { moment(Date(timeIntervalSince1970: TimeInterval($0.createdAt))).day == today }.map { find in
            let time = moment(Date(timeIntervalSince1970: TimeInterval(find.createdAt)))
            let minute = (time.seconds + Int64(time.offset)) % 86_400 / 60
            let developed = find.state == .waiting ? " \(find.photos.count { $0.recipe != nil })/\(find.photos.count)" : ""
            return String(format: "%02d:%02d", Int(minute / 60), Int(minute % 60)) + " \(find.kind.rawValue) \(find.state.rawValue)\(developed)"
        }
        let others = failed.subtracting(unreadableSince.keys).count
        let left = unseen.filter { !inCloud.contains($0.id) }, again = left.count { store.surveyed[$0.id] != nil }, never = left.count - again
        var looks: [String] = []
        if never > 0 { looks.append("\(never) to look at") }
        if again > 0 { looks.append("\(again) to look at again") }
        if !videoFailedSince.isEmpty { looks.append("\(videoFailedSince.count) videos can't be searched") }
        if fetched.photos > 0 || !notFetched.isEmpty {
            looks.append("fetched \(fetched.photos) from iCloud in \(Int(fetched.seconds)) s, \(fetched.bytes / 1_000) kB came in")
        }
        if !notFetched.isEmpty { looks.append("\(notFetched.count) couldn't be fetched") }
        let looking: String? = looks.isEmpty ? nil : looks.joined(separator: "; ")
        let parts: [String?] = [
            reason,
            "made today: " + (made.isEmpty ? "none" : made.joined(separator: " + ")),
            waited > 0 ? "waited \(waited) s for another round" : nil,
            removed > 0 ? "removed \(removed) whose photos are gone" : nil,
            leftOut > 0 ? "left out \(leftOut) that would look the same" : nil,
            others == 0 ? nil : "\(others) photos failed",
            unreadableSince.isEmpty ? nil : "\(unreadableSince.count) can't be looked at",
            looking,
            copyAccount,
            editProblems.isEmpty ? nil : "not edited: " + editProblems.sorted().joined(separator: ", "),
            inCloud.isEmpty ? nil : "\(inCloud.count) only in iCloud",
            progress.looked < progress.photos ? "looked at \(progress.looked) of \(progress.photos)" : nil,
        ]
        return parts.compactMap { $0 }.joined(separator: "; ")
    }

    private var copyAccount: String? { copyProblems.isEmpty ? nil : "copies not saved: " + copyProblems.sorted().joined(separator: ", ") }

    private func begin() async throws {
        failed = []
        editProblems = []
        removed = 0
        leftOut = 0
        styles = [:]
        freedom = chosenFreedom()
        notFetched = []
        fetched = (0, 0, 0)
        lookFirst = nil
        unmet = nil
        metFirst = []
        mayHaveNew = true
        spent = [:]
        let began = ContinuousClock.now
        photos = await library.photos()
        note("the library", since: began)
        // One that was just taken on another device may be on its way.
        let settled = Set(photos.filter { now().timeIntervalSince($0.taken) > 2 * 86_400 }.map(\.id))
        func isLeftAlone(_ photo: String, _ since: Date) -> Bool { settled.contains(photo) && (0..<86_400).contains(now().timeIntervalSince(since)) }
        unreadableSince = unreadableSince.filter { isLeftAlone($0.key, $0.value) }
        inCloudSince = inCloudSince.filter { isLeftAlone($0.key, $0.value) }
        videoFailedSince = videoFailedSince.filter { isLeftAlone($0.key, $0.value) }
        notEdited = notEdited.filter { (0..<86_400).contains(now().timeIntervalSince($0.value)) }
        failed = Set(unreadableSince.keys).union(notEdited.keys)
        inCloud = Set(inCloudSince.keys)
        let stable = Set(store.suggestions.values.flatMap(\.photos).map(\.photo))
        let asked = ContinuousClock.now
        let found = await library.ids(forStable: Array(stable))
        note("finding known photos", since: asked)
        // A photo may be shared to the app during the wait. It wasn't looked up, so it isn't gone.
        for photo in stable { localIDs[photo] = found[photo] }
        try await settleInterrupted()
        let kept = Set(store.suggestions.values.flatMap(\.photos).filter { $0.kept == true }.compactMap { localIDs[$0.photo] })
        edited = await library.edited(Array(kept))
        for suggestion in store.suggestions.values {
            if let expired = suggestion.expired(now: seconds) {
                try store.save(expired)
            } else if library.isAllowed, [.waiting, .shown].contains(suggestion.state),
                      suggestion.photos.allSatisfy({ stable.contains($0.photo) && found[$0.photo] == nil }) {
                // The user deleted the photo, so there is nothing to suggest.
                try store.remove(suggestion)
                removed += 1
            }
        }
        let needed = store.suggestions.values.filter { [.waiting, .shown, .kept].contains($0.state) || $0.undone(now: seconds) != nil }
        library.clear(except: Set(needed.flatMap(\.photos).map(\.photo)))
        await leaveOutHidden()
        // They are only waiting if the user wanted the originals edited when they were developed.
        for suggestion in store.suggestions.values where suggestion.state == .waiting {
            for photo in suggestion.photos where photo.recipe != nil {
                if let id = localIDs[photo.photo], isTooAlike(id) { try leaveOut(photo.photo, of: suggestion.id) }
            }
        }
    }

    private func step() async throws -> Step {
        if let (suggestion, photos) = nextEdits(), await mayAsk() {
            try await edit(photos, in: suggestion)
            return .saved
        }
        if let photo = nextCopy() {
            try await saveCopy(photo)
            return .saved
        }
        if await meetInFinds() { return .met }
        // Looking closer is looking too, so it keeps to his turns, unless somebody is waiting for it.
        if series != nil, !round.isOver || isMyTurn() { return try await stepOfSeries() }
        if let step = try await stepOfRound() { return step }
        if let (suggestion, photo) = nextToDevelop() {
            try await develop(photo, in: suggestion, mayDownload: mayDownload())
            return .developed
        }
        // Also when enough is waiting, because the new ones go first. Those only in iCloud aren't waited for.
        if series == nil, try await planNew(unseen.filter { !inCloud.contains($0.id) && !notFetched.contains($0.id) }) { return .planned }
        let began = ContinuousClock.now
        let next = await next()
        note("choosing", since: began)
        let ready = store.suggestions.values.count { $0.isReady(now: seconds) }
        let mayLook = !next.photos.isEmpty && isMyTurn()
        if !next.photos.isEmpty, store.surveyed.count < Self.looksBeforePlanning || ready >= Self.readyBeforeLookingOn {
            guard mayLook else { return .idle }
            return .looked(try await look(at: next.photos, mayFetch: next.mayFetch))
        }
        // Before an older one takes the only place there is today.
        if series == nil, let since = newSince, next.photos.contains(where: { isNew($0, since) && !inCloud.contains($0.id) }) {
            guard mayLook else { return .idle }
            return .looked(try await look(at: next.photos, mayFetch: next.mayFetch))
        }
        if series == nil, hasRoom(), try await plan() { return .planned }
        guard mayLook else { return .idle }
        return .looked(try await look(at: next.photos, mayFetch: next.mayFetch))
    }

    // MARK: The people and animals

    /// Finds out who is in the next photo of a find that the user may be about to see, so he can ask or say who it is.
    /// Only when somebody is there or waits for it, because in the background the photos matter most. False if there are no more.
    private func meetInFinds() async -> Bool {
        guard let people, await people.people.isOn else { return false }
        if round.isOver, await !mayAsk() { return false }
        let finds = store.suggestions.values.filter { $0.state == .waiting && $0.kind != .asked }.sorted { ($1.createdAt, $1.id) < ($0.createdAt, $0.id) }
        for photo in finds.flatMap(\.photos).map(\.photo) where !metFirst.contains(photo) {
            metFirst.insert(photo)
            guard let id = await localID(photo) else { continue }
            let library = library, mayFetch = await mayDownload()
            if (try? await people.look(at: id) { try await library.picture(of: id, longestSide: Self.previewSide, mayDownload: mayFetch) }) == true {
                isToSort = true
                return true
            }
        }
        if !isToSort { return false }
        isToSort = false
        await people.rest()
        await leaveOutHidden()
        return true
    }

    /// Finds out who is in a few photos, if the user has said yes. False if there are no more.
    private func meet() async throws -> Bool {
        guard let people, await people.people.isOn else { return false }
        if unmet == nil {
            // An empty library is more likely one that can't be seen right now.
            if !photos.isEmpty { try? await people.keepOnly(Set(photos.map(\.id))) }
            // A whole library can take weeks in the background, so those he is about to show come first, and then the newest.
            var waiting: Set<String> = []
            for photo in store.suggestions.values.filter({ $0.state == .waiting }).flatMap(\.photos) {
                if let id = await localID(photo.photo) { waiting.insert(id) }
            }
            let ids = photos.filter { photo in
                !photo.isScreenshot && !failed.contains(photo.id) && store.surveyed[photo.id]?.isDocument == false
            }.sorted { $0.taken > $1.taken }.map(\.id)
            unmet = await people.unseen(ids.filter(waiting.contains) + ids.filter { !waiting.contains($0) })
        }
        guard let next = unmet?.prefix(Self.glancesPerStep), !next.isEmpty, isMyTurn() else { return false }
        unmet?.removeFirst(next.count)
        let library = library
        for photo in next where !Task.isCancelled {
            // One that is only in iCloud, or that the tools can't read, waits for another round.
            _ = try? await people.look(at: photo) { try await library.picture(of: photo, longestSide: Self.previewSide, mayDownload: false) }
        }
        return true
    }

    /// Takes what is waiting out of the buffer if someone the user doesn't want to see is in it. What the user asked for stays.
    private func leaveOutHidden() async {
        hidden = await people?.people.hiddenPhotos ?? []
        if hidden.isEmpty { return }
        for suggestion in store.suggestions.values where suggestion.state == .waiting && suggestion.kind != .asked {
            var left = suggestion
            for photo in suggestion.photos where localIDs[photo.photo].map(hidden.contains) == true {
                guard let next = left.without(photo.photo, now: seconds) else {
                    try? store.remove(suggestion)
                    left = suggestion
                    break
                }
                left = next
            }
            if left != suggestion { try? store.save(left) }
        }
    }

    /// "Don't show me this one."
    func hide(_ id: String, _ isHidden: Bool) async throws {
        try await people?.change { $0.hide(id, isHidden) }
        for photo in store.suggestions.values.filter({ $0.state == .waiting }).flatMap(\.photos) { _ = await localID(photo.photo) }
        await leaveOutHidden()
    }

    /// A square picture of a face or an animal, with a little air around it.
    func portrait(of sighting: String) async -> CGImage? {
        guard let place = await people?.place(of: sighting),
              let image = try? await library.picture(of: place.photo, longestSide: Self.previewSide, mayDownload: true) else { return nil }
        let width = Double(image.width), height = Double(image.height), box = place.box
        let side = min(max(box.width * width, box.height * height) * 1.3, width, height)
        let x = min(max((box.x + box.width / 2) * width - side / 2, 0), width - side)
        let y = min(max((box.y + box.height / 2) * height - side / 2, 0), height - side)
        return image.cropping(to: CGRect(x: x, y: y, width: side, height: side).integral)
    }

    private func hasRoom(forNew: Bool = false) -> Bool {
        pace.hasRoom(in: Array(store.suggestions.values), forNew: forNew, today: moment(now()).day) {
            moment(Date(timeIntervalSince1970: TimeInterval($0))).day
        }
    }

    /// Whether he may look through the library now, or should leave it for a while.
    private func isMyTurn() -> Bool {
        let time = now()
        if let began = turnBegan, time >= began {
            let passed = time.timeIntervalSince(began)
            if passed < pace.turn { return true }
            if passed < pace.every { return false }
        }
        turnBegan = time
        return true
    }

    private var unseen: [LibraryPhoto] {
        photos.filter { photo in
            guard !failed.contains(photo.id) else { return false }
            guard let seen = store.surveyed[photo.id] else { return true }
            return freedom.mayRepair && photo.hasVideo && seen.isSought != true && videoFailedSince[photo.id] == nil
        }
    }

    /// Gives how many it could see.
    private func look(at photos: [LibraryPhoto], mayFetch: Bool) async throws -> Int {
        var found: [Surveyed] = []
        for photo in photos {
            guard let image = await glanced(at: photo.id, mayFetch: mayFetch) else { continue }
            let glance = await eyes.glance(at: image)
            var seen = Surveyed(id: photo.id, score: glance.score, look: differenceHash(of: image), isDocument: glance.isDocument)
            if freedom.mayRepair, photo.hasVideo {
                do {
                    seen.sharper = try await sharperMoment(than: image, of: photo.id)
                    seen.isSought = true
                } catch {
                    // Being stopped says nothing about the video.
                    if !Task.isCancelled { videoFailedSince[photo.id] = now() }
                }
            }
            found.append(seen)
        }
        try store.add(found)
        return found.count
    }

    /// Nil if the photo is sharp enough, or its video has nothing better.
    private func sharperMoment(than image: CGImage, of id: String) async throws -> SharperMoment? {
        let shaken = Shaken.chance(in: try Picture(image))
        guard Sharper.isWorthSeeking(shaken: shaken) else { return nil }
        let video = try await library.frames(of: id, longestSide: Self.glanceSide, mayDownload: mayDownload())
        let photo = Sharper.Frame(
            fromPhoto: 0, shaken: shaken, look: differenceHash(of: image), faces: Sharper.Faces(try await eyes.scene(in: image).faces)
        )
        var frames = try video.map {
            Sharper.Frame(
                fromPhoto: $0.fromPhoto, shaken: Shaken.chance(in: try Picture($0.image)), look: differenceHash(of: $0.image), faces: photo.faces
            )
        }
        // Looking for faces is slow, so it's only done in the frame that would win.
        while let place = Sharper.choose(insteadOf: photo, among: frames) {
            frames[place].faces = Sharper.Faces(try await eyes.scene(in: video[place].image).faces)
            if frames[place].faces.hasAll(of: photo.faces) {
                return SharperMoment(seconds: video[place].seconds, score: await eyes.glance(at: video[place].image).score)
            }
        }
        return nil
    }

    /// The moment to use instead of the photo, if the user allows it.
    private func sharper(_ id: String) -> SharperMoment? {
        guard freedom.mayRepair, let moment = store.surveyed[id]?.sharper,
              photos.contains(where: { $0.id == id && $0.hasVideo }) else { return nil }
        return moment
    }

    /// The photo itself, or the frame its recipe was made for.
    private func picture(of id: String, moment: Double?, longestSide: Int = Darkroom.previewSide, mayDownload: Bool) async throws -> CGImage {
        if let moment { return try await library.frame(of: id, at: moment, mayDownload: mayDownload) }
        return try await library.picture(of: id, longestSide: longestSide, mayDownload: mayDownload)
    }

    private func glanced(at photo: String, mayFetch: Bool) async -> CGImage? {
        do {
            return try await library.picture(of: photo, longestSide: Self.glanceSide, mayDownload: false)
        } catch PhotoLibraryError.inCloud {
            inCloud.insert(photo)
            inCloudSince[photo] = now()
            guard mayFetch, await mayDownload() else { return nil }
            let today = moment(now()).day
            if fetchDay != today { (fetchDay, fetches) = (today, 0) }
            fetches += 1
            let began = ContinuousClock.now, before = received()
            let image = try? await library.picture(of: photo, longestSide: Self.glanceSide, mayDownload: true)
            fetched.seconds += (ContinuousClock.now - began) / .seconds(1)
            fetched.bytes += Int64(received() &- before)
            // At once, because iOS may quit the app at any time, and the next round would fetch as many again.
            defer { remember() }
            guard let image else {
                notFetched.insert(photo)
                if !Task.isCancelled { hardToFetch.insert(photo) }
                return nil
            }
            fetched.photos += 1
            hardToFetch.remove(photo)
            inCloud.remove(photo)
            inCloudSince[photo] = nil
            return image
        } catch {
            failed.insert(photo)
            unreadableSince[photo] = now()
            return nil
        }
    }

    /// A few photos to look at. First from all over the library, so that ranks mean something, then those taken since last time, and then a whole trip at a time.
    /// What a trip or an event needs may be fetched, and a few others when there is nothing else left.
    private func next() async -> (photos: [LibraryPhoto], mayFetch: Bool) {
        let unseen = self.unseen.filter { !notFetched.contains($0.id) }
        let here = unseen.filter { !inCloud.contains($0.id) }
        if store.surveyed.count >= Self.looksBeforePlanning, let since = newSince {
            let new = here.filter { isNew($0, since) }
            if !new.isEmpty { return (Array(new.prefix(Self.glancesPerStep)), false) }
        }
        if !unseen.isEmpty, here.isEmpty || store.surveyed.count >= Self.looksBeforePlanning {
            let mayFetch = await mayDownload()
            let within = mayFetch ? unseen : here
            func rest() -> [LibraryPhoto] { within.filter { lookFirst?.contains($0.id) == true } }
            // When one is done, this finds another. If there was none, there won't be until something changes.
            if lookFirst?.isEmpty != true, rest().isEmpty {
                let outOfReach = mayFetch ? notFetched : notFetched.union(inCloud)
                lookFirst = Set(SeriesFinder.toLookAt(facts(), outOfReach: outOfReach, now: moment(now())))
            }
            let first = rest()
            if !first.isEmpty { return (Array(first.prefix(Self.glancesPerStep)), mayFetch) }
        }
        if here.isEmpty { return (await fewFromICloud(among: unseen), true) }
        // Those he has seen before can be thousands, when the user has just let him go further. They come after the new ones.
        let never = here.filter { store.surveyed[$0.id] == nil }
        return ((never.isEmpty ? here : never).map { (fingerprint($0.id), $0) }.sorted { $0.0 < $1.0 }.prefix(Self.glancesPerStep).map(\.1), false)
    }

    /// On a device that saves space, most of the library is only in iCloud, and with it the photos that are most forgotten.
    /// So when there is nothing else to look at, he fetches some of them every day. What a trip lacks goes first and counts too.
    private func fewFromICloud(among unseen: [LibraryPhoto]) async -> [LibraryPhoto] {
        let left = mayFetchToday
        let wanted = unseen.filter { store.surveyed[$0.id] == nil && !$0.isScreenshot }
        guard left > 0, !wanted.isEmpty, await isOnPower(), await mayDownload() else { return [] }
        let order = wanted.map { (isHard: hardToFetch.contains($0.id) ? 1 : 0, number: fingerprint($0.id), photo: $0) }
        return order.sorted { ($0.isHard, $0.number) < ($1.isHard, $1.number) }.prefix(min(left, Self.glancesPerStep)).map(\.photo)
    }

    /// Also about photos he hasn't looked at yet, so that half a trip isn't taken for a whole one.
    private func facts() -> [PhotoFacts] {
        let known = photos.filter { !failed.contains($0.id) }
        let seen = known.compactMap { photo in
            store.surveyed[photo.id].map { (id: photo.id, score: (freedom.mayRepair && photo.hasVideo ? $0.sharper?.score : nil) ?? $0.score ?? 0) }
        }
        let places = Dictionary(uniqueKeysWithValues: zip(seen.map(\.id), ranks(seen.map(\.score))))
        var used: Set<String> = [], usedInSeries: Set<String> = [], notForSeries: Set<String> = []
        for suggestion in store.suggestions.values {
            let ids = suggestion.photos.compactMap { localIDs[$0.photo] }
            // Only photos with a sharper moment look different on another step.
            let isDifferent = ids.contains { store.surveyed[$0]?.sharper != nil }
            if suggestion.maySuggestAgain(now: seconds, at: freedom, isClearlyDifferent: isDifferent) { continue }
            used.formUnion(ids)
            if suggestion.kind.isSeries { usedInSeries.formUnion(ids) }
            if !suggestion.mayJoinSeries { notForSeries.formUnion(ids) }
        }
        return known.map { photo in
            let look = store.surveyed[photo.id], isLeftOut = hidden.contains(photo.id) || isTooAlike(photo.id)
            return PhotoFacts(
                id: photo.id, taken: moment(photo.taken), latitude: photo.latitude, longitude: photo.longitude,
                rank: places[photo.id] ?? 0, look: look?.look, isScreenshot: photo.isScreenshot, isDocument: look?.isDocument ?? false,
                isUnavailable: used.contains(photo.id) || isLeftOut, wasInSeries: usedInSeries.contains(photo.id),
                mayJoinSeries: used.contains(photo.id) && !notForSeries.contains(photo.id) && !isLeftOut, isSeen: look != nil
            )
        }
    }

    private var newSince: Int64? { DarkroomTime.newSince(Array(store.suggestions.values), taken: whenTaken) }

    private func isNew(_ photo: LibraryPhoto, _ since: Int64) -> Bool { Int64(photo.taken.timeIntervalSince1970) > since }

    /// Suggests the best photo taken since last time, once they have all been looked at.
    private func planNew(_ unseen: [LibraryPhoto]) async throws -> Bool {
        guard mayHaveNew, hasRoom(forNew: true), unseen.isEmpty || store.surveyed.count >= Self.looksBeforePlanning,
              let since = newSince, !unseen.contains(where: { isNew($0, since) }) else { return false }
        guard let pick = Picker.new(facts(), since: since, now: moment(now())) else {
            mayHaveNew = false
            return false
        }
        try await suggest(.single, [pick.photo])
        return true
    }

    private func plan() async throws -> Bool {
        var facts = facts()
        if !inCloud.isEmpty {
            // A trip waits for those it lacks. Nothing else does.
            let together = SeriesFinder.together(facts)
            facts.removeAll { !$0.isSeen && inCloud.contains($0.id) && !together.contains($0.id) }
        }
        guard let plan = Picker.next(facts, now: moment(now()), since: newSince, taste: store.taste, random: &random) else { return false }
        if plan.kind.isSeries {
            series = SeriesInProgress(plan, in: facts, known: store.alikeLimit)
        } else {
            try await suggest(plan.kind, plan.photos)
        }
        return true
    }

    /// Looks closer at a few photos of the series that was picked, or chooses among them when all have been looked at.
    private func stepOfSeries() async throws -> Step {
        guard var working = series else { return .planned }
        for photo in working.next(Self.glancesPerStep) {
            var image: CGImage?
            if let moment = sharper(photo)?.seconds { image = try? await library.frame(of: photo, at: moment, mayDownload: false) }
            if image == nil { image = try? await library.picture(of: photo, longestSide: Self.closerSide, mayDownload: false) }
            // The phone may only have a small one, with the rest in iCloud.
            if image == nil { image = try? await library.picture(of: photo, longestSide: Self.glanceSide, mayDownload: false) }
            // Or none at all, if it was fetched for the first look.
            if image == nil, await mayDownload() { image = try? await library.picture(of: photo, longestSide: Self.glanceSide, mayDownload: true) }
            if let image { working.add(await eyes.closerLook(at: image), of: photo) }
        }
        guard working.isDone else {
            series = working
            return .planned
        }
        series = nil
        if store.alikeLimit == nil, let limit = working.limit() { try store.setAlikeLimit(limit) }
        try await suggest(working.kind, working.choose(limit: store.alikeLimit))
        return .planned
    }

    private func suggest(_ kind: Suggestion.Kind, _ photos: [String]) async throws {
        let stable = await library.stableIDs(for: photos)
        guard stable.count == photos.count else {
            failed.formUnion(photos.filter { stable[$0] == nil })
            return   // the next step tries again without them
        }
        for (local, stable) in stable { localIDs[stable] = local }
        let new = Suggestion(id: UUID().uuidString, kind: kind, photos: photos.map { stable[$0]! }, now: seconds, device: store.device)
        try store.save(new)
        if kind.isSeries { lookFirst = nil }
        if round == .looking { round = .developing(new.id) }
    }

    private func nextToDevelop() -> (Suggestion, String)? {
        let oldestFirst = suggestions.reversed()
        for suggestion in oldestFirst.filter({ round == .developing($0.id) }) + oldestFirst where suggestion.state == .waiting {
            if let photo = suggestion.photos.first(where: { $0.recipe == nil && !failed.contains($0.photo) }) {
                return (suggestion, photo.photo)
            }
        }
        return nil
    }

    private func develop(_ photo: String, in suggestion: Suggestion, mayDownload: Bool) async throws {
        do {
            guard let id = localIDs[photo] else { throw PhotoLibraryError.missing }
            let moment = sharper(id)?.seconds
            let image = try await self.picture(of: id, moment: moment, mayDownload: mayDownload)
            let picture = try Picture(image), measured = picture.measured
            if let earlier = keptBefore(photo, in: suggestion) {
                let preview = try Renderer(picture, earlier, depth: try await self.depth(in: image, for: earlier)).picture().file(quality: 0.85)
                guard let developed = store.suggestions[suggestion.id]?.developed(photo, recipe: earlier, at: freedom, now: seconds) else { return }
                try store.writePreview(preview, of: photo, in: suggestion.id)
                try store.save(developed)
                return
            }
            var scene = try await eyes.scene(in: image)
            // From above there is no up, so the photo may be turned to suit the animals in it.
            if let pair = scene.pair, let file = try? await library.original(of: id, mayDownload: mayDownload),
               let down = Picture.degreesDown(in: file), down >= 60 { scene.upright = pair }

            let style = try await self.style(for: photo, measured: measured, hasFaces: !scene.faces.isEmpty, in: suggestion, mayDownload: mayDownload)
            var recipe = Recipe(
                balance: Balance(for: measured, faces: scene.faces.map(picture.light(ofFace:)), style: style), style: style,
                crop: Cropper.choose(scene, turned: await turned(picture, scene)), moment: moment
            )
            // Only one photo in a series may get a touch.
            var depth: Depth?
            if scene.subject != nil, suggestion.photos.allSatisfy({ ($0.recipe ?? keptBefore($0.photo, in: suggestion))?.touch == nil }) {
                depth = await eyes.depth(in: image)
                recipe.touch = Touch.choose(for: scene, picture: picture, depth: depth)
                if recipe.touch?.kind == .fisheye { recipe.crop = nil }   // the bend is made to fit the whole photo
            }
            if mayLeaveOut(suggestion) {
                let isAlike = !Change.isEnough(from: picture, by: recipe)
                if var seen = store.surveyed[id], isAlike != (seen.isAlike == true) {
                    seen.isAlike = isAlike
                    try store.add([seen])
                }
                if isAlike, chosenSaving() == .copy {
                    try leaveOut(photo, of: suggestion.id)
                    return
                }
            }
            let preview = try Renderer(picture, recipe, depth: depth).picture().file(quality: 0.85)
            // The user may have done something with it in the meantime.
            guard let developed = store.suggestions[suggestion.id]?.developed(photo, recipe: recipe, at: freedom, now: seconds) else { return }
            try store.writePreview(preview, of: photo, in: suggestion.id)
            try store.save(developed)
        } catch is PhotoLibraryError {
            failed.insert(photo)
        } catch let error where !(error is CocoaError) {
            failed.insert(photo)   // Vision could not look at it
        }
    }

    /// Whether a copy of it would be the same photo twice. Small changes are welcome when the original is edited, and a sharper moment makes another photo of it.
    private func isTooAlike(_ id: String) -> Bool {
        store.surveyed[id]?.isAlike == true && sharper(id) == nil && chosenSaving() == .copy
    }

    /// Not what the user asked for, or took back out of the bin.
    private func mayLeaveOut(_ suggestion: Suggestion) -> Bool { suggestion.kind != .asked && !store.isWanted(suggestion.id) }

    /// Takes a photo out of a suggestion that is waiting. A series that gets too short is found again without it.
    private func leaveOut(_ photo: String, of id: String) throws {
        guard let suggestion = store.suggestions[id], suggestion.state == .waiting, mayLeaveOut(suggestion) else { return }
        leftOut += 1
        let isTooShort = suggestion.kind.isSeries && suggestion.photos.count <= Proposals.seriesMin
        if !isTooShort, let left = suggestion.without(photo, now: seconds) {
            try store.save(left)
        } else {
            try store.remove(suggestion)
            if round == .developing(id) { round = .looking }
        }
    }

    /// Where a photo in a series was kept on its own before. Not if it has been edited since, as it is another picture then.
    private func keptAlone(_ photo: String, before series: Suggestion) -> [Suggestion] {
        guard series.kind.isSeries else { return [] }
        let editedAt = localIDs[photo].flatMap { edited[$0] }.map { Int64($0.timeIntervalSince1970) } ?? .min
        return store.suggestions.values.filter { other in
            !other.kind.isSeries && (other.state == .kept || other.state == .saved)
                && editedAt <= other.decidedAt ?? 0 && other.photos.contains { $0.photo == photo && $0.kept == true }
        }
    }

    /// The recipe of a photo that was kept on its own before it came along in a series. It looks the same there, so it isn't saved twice.
    private func keptBefore(_ photo: String, in series: Suggestion) -> Recipe? {
        keptAlone(photo, before: series).first { $0.freedom ?? Freedom.classic.rawValue == freedom.rawValue }?
            .photos.first { $0.photo == photo }?.recipe
    }

    /// Whether the very same copy is in the library already, from when the photo was shown on its own.
    private func hasSameCopy(_ photo: SuggestedPhoto, in suggestion: Suggestion) -> Bool {
        keptAlone(photo.photo, before: suggestion).contains { other in
            other.photos.contains { $0.photo == photo.photo && $0.recipe == photo.recipe }
                && (other.state == .saved || store.isCopySaved(photo.photo, in: other.id))
        }
    }

    /// What is in a photo that leans, once it is turned level. Nil if the subject isn't found again.
    /// A box around something that leans is too large, so this keeps more of the photo.
    private func turned(_ picture: Picture, _ scene: SceneFacts) async -> SceneFacts? {
        let lean = Cropper.lean(scene)
        guard lean != 0, let subject = scene.subject, scene.people.isEmpty, scene.faces.isEmpty else { return nil }
        var level = Crop.whole
        level.angle = -lean
        guard let image = try? Renderer(picture, Recipe(balance: .none, style: .none, crop: level)).picture().image(),
              let found = try? await eyes.scene(in: image), let again = found.subject,
              found.people.isEmpty, found.faces.isEmpty,
              again.width * again.height >= subject.width * subject.height / 2 else { return nil }
        return found
    }

    /// What a blurred background needs. Without it the photo would not look like its recipe, so then it fails.
    /// The image is as large as when the recipe was made.
    private func depth(in image: CGImage, for recipe: Recipe) async throws -> Depth? {
        guard recipe.touch?.kind == .bokeh else { return nil }
        guard let found = await eyes.depth(in: image) else { throw PhotoLibraryError.unreadable }
        return found
    }

    /// The photos in a series are given their styles together, once in a round.
    private func style(for photo: String, measured: Measured, hasFaces: Bool, in suggestion: Suggestion, mayDownload: Bool) async throws -> Style {
        guard suggestion.kind.isSeries else { return StyleName.choose([measured], hasFaces: hasFaces, taste: store.taste).style }
        if let known = styles[suggestion.id]?[photo] { return known.style }
        var all: [(photo: String, measured: Measured)] = []
        for other in suggestion.photos {
            if other.photo == photo {
                all.append((photo, measured))
            } else if let id = localIDs[other.photo],
                      let image = try? await library.picture(of: id, longestSide: Self.glanceSide, mayDownload: mayDownload) {
                all.append((other.photo, try Picture(image).measured))
            }
        }
        // One that was kept before has its own.
        let colour = suggestion.photos.lazy.filter { self.keptBefore($0.photo, in: suggestion) == nil }
            .compactMap { $0.recipe.flatMap { StyleName(rawValue: $0.style.name) } }.first { $0 != .mono }
        let chosen = StyleName.chooseSeries(all.map(\.measured), hasFaces: hasFaces, taste: store.taste, colour: colour)
        let found = Dictionary(uniqueKeysWithValues: zip(all.map(\.photo), chosen))
        styles[suggestion.id] = found
        return found[photo]!.style
    }

    // MARK: A photo the user picked

    /// Develops a photo that was shared to the app, right away. Gives the suggestion to open, which is an earlier one
    /// if the photo is waiting for an answer already.
    func ask(for file: Data) async throws -> Suggestion {
        guard let source = CGImageSourceCreateWithData(file as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: Self.glanceSide,
              ] as CFDictionary)
        else { throw PhotoLibraryError.unreadable }

        let known = await original(of: file, looksLike: image)
        let photo = try known ?? library.take(file)
        let earlier = suggestions.first { suggestion in
            [.waiting, .shown].contains(suggestion.state) && suggestion.photos.contains { $0.photo == photo && ($0.recipe != nil || suggestion.photos.count == 1) }
        }
        let asked = earlier ?? Suggestion(id: UUID().uuidString, kind: .asked, photos: [photo], now: seconds, device: store.device)
        if earlier == nil { try store.save(asked) } else { try store.markWanted(asked.id) }
        _ = await localID(photo)
        if asked.photos.contains(where: { $0.photo == photo && $0.recipe == nil }) { try await develop(photo, in: asked, mayDownload: true) }
        guard let developed = store.suggestions[asked.id], developed.photos.contains(where: { $0.photo == photo && $0.recipe != nil }) else {
            if earlier == nil, let failed = store.suggestions[asked.id] { try store.remove(failed) }
            throw PhotoLibraryError.unreadable
        }
        return developed
    }

    /// The photo in the library that a shared file was made from, if there is no doubt. iOS hands over a copy that
    /// doesn't say, so this goes by the second it was taken and what it looks like.
    private func original(of file: Data, looksLike image: CGImage) async -> String? {
        guard library.isAllowed, let taken = dateTaken(of: file), let look = differenceHash(of: image) else { return nil }
        var alike: [String] = []
        for photo in await library.photos() where abs(photo.taken.timeIntervalSince(taken)) < 1 {
            guard let other = try? await library.picture(of: photo.id, longestSide: Self.glanceSide, mayDownload: true),
                  let otherLook = differenceHash(of: other), (look ^ otherLook).nonzeroBitCount <= 4 else { continue }
            alike.append(photo.id)
        }
        guard alike.count == 1 else { return nil }
        return await library.stableIDs(for: alike)[alike[0]]
    }

    // MARK: The user's answers

    func show(_ id: String) throws {
        openID = id
        guard let shown = store.suggestions[id]?.shown(now: seconds) else { return }
        try store.save(shown)
    }

    /// The user no longer looks at any suggestion.
    func close() { openID = nil }

    /// Notes which photos of a series are kept so far. The copies of new ones are made by the next steps, and those of
    /// photos that are no longer kept are removed. Gives the photos that stay kept because the user didn't let their copy go.
    func keep(_ id: String, _ keep: Set<String>) async throws -> Set<String> {
        guard let shown = store.suggestions[id], let next = shown.keeping(keep, now: seconds), next.photos != shown.photos else { return [] }
        try store.save(next)
        var stuck: Set<String> = []
        for photo in shown.photos where photo.kept == true && !keep.contains(photo.photo) && store.isCopySaved(photo.photo, in: id) {
            if try await !removeCopy(of: photo.photo, in: id) { stuck.insert(photo.photo) }
        }
        return stuck
    }

    /// False if the user said no. Then the photo is kept again.
    private func removeCopy(of photo: String, in id: String) async throws -> Bool {
        let copy = store.copyID(of: photo, in: id), isEdit = store.isEdit(photo, in: id)
        if copy != nil || isEdit {
            do {
                if let copy { try await library.removeCopy(copy) }
                if isEdit, let original = await localID(photo) { try await library.undoEdit(original) }
            } catch {
                // The user may have answered more in the meantime.
                let kept = store.suggestions[id]?.photos.filter { $0.kept == true }.map(\.photo) ?? []
                if let again = store.suggestions[id]?.keeping(Set(kept + [photo]), now: seconds) { try store.save(again) }
                return false
            }
        }
        try store.markCopyRemoved(photo, in: id)
        return true
    }

    /// The photos of a suggestion whose copies are in the library, and those that couldn't be saved yet.
    func copies(of id: String) -> (saved: Set<String>, failed: Set<String>) {
        let kept = store.suggestions[id]?.photos.filter { $0.kept == true }.map(\.photo) ?? []
        let saved = Set(kept.filter { store.isCopySaved($0, in: id) })
        return (saved, failed.intersection(kept).subtracting(saved))
    }

    /// A find that the user has answered, where photos they kept aren't saved yet.
    struct Unsaved: Equatable, Sendable {
        var find: String
        var photos: [String]
        var hasFailed: Bool
    }

    /// The one that has waited longest. Photos that are gone from the library are left out, because they will never be saved.
    var unsaved: Unsaved? {
        for suggestion in store.suggestions.values.filter({ $0.state == .kept }).sorted(by: { ($0.decidedAt ?? 0, $0.id) < ($1.decidedAt ?? 0, $1.id) }) {
            let left = suggestion.photos.filter { $0.kept == true && !store.isCopySaved($0.photo, in: suggestion.id) }.map(\.photo)
                .filter { localIDs[$0] != nil }
            if !left.isEmpty { return Unsaved(find: suggestion.id, photos: left, hasFailed: !failed.isDisjoint(with: left)) }
        }
        return nil
    }

    /// Those that got a copy although the user wants the originals edited, and why.
    func copiedInstead(of id: String) -> [String: CopyReason] {
        guard chosenSaving() == .edit else { return [:] }
        let saved = copies(of: id).saved
        return copyInstead.filter { saved.contains($0.key) && !store.isEdit($0.key, in: id) }
    }

    /// Tries those that couldn't be saved again, from the next round or step.
    func retry(_ id: String) { forgive(copies(of: id).failed) }

    private func forgive(_ photos: Set<String>) {
        failed.subtract(photos)
        for photo in photos { notEdited[photo] = nil }
    }

    /// The user would rather have copies of those that couldn't be made into edits, or than wait for Photos.
    func giveCopies(of id: String) {
        if store.suggestions[id]?.state == .kept { editing?.cancel() }
        let left = copies(of: id).failed
        for photo in left { copyInstead[photo] = .askedFor }
        forgive(left)
    }

    /// The user knows that their own edits of these can't be brought back. Without that they get copies.
    func markWarned(_ photos: Set<String>, in id: String) throws { try store.markWarned(photos, in: id) }

    /// Whether the original of a suggested photo can be edited, so the user can be told before they answer.
    /// Nil if it can't be told right now.
    func mayEdit(_ photo: String) async -> MayEdit? {
        guard let id = await localID(photo) else { return nil }
        return try? await library.mayEdit(id, mayDownload: true)   // the user is looking at it
    }

    private func isKept(_ photo: String, in id: String) -> Bool {
        store.suggestions[id]?.photos.contains { $0.photo == photo && $0.kept == true } ?? false
    }

    /// Keeps all, some or none of the photos. The copies are made by the next steps.
    func decide(_ id: String, keep: Set<String>) throws {
        guard let suggestion = store.suggestions[id], let decided = suggestion.decided(keep: keep, now: seconds) else { return }
        try store.save(decided)
        var taste = store.taste
        for key in Taste.keys(suggestion.kind, style: nil, reason: nil) { taste = taste.after(key, kept: decided.state == .kept) }
        let answers = Taste.answers(suggestion.photos.compactMap { photo in photo.recipe.map { (style: $0.style.name, kept: keep.contains(photo.photo)) } })
        for answer in answers {
            for key in Taste.keys(.asked, style: answer.style, reason: nil) { taste = taste.after(key, kept: answer.kept) }
        }
        try store.learn(taste)

        var tally = store.tally
        tally.statistics = tally.statistics.counting(Edit.decided(suggestion, keep: keep, uncropped: []), now: seconds)
        try store.save(tally)
    }

    func undo(_ id: String) throws {
        guard let undone = store.suggestions[id]?.undone(now: seconds) else { return }
        try store.markWanted(id)
        try store.save(undone)
    }

    // MARK: Anonymous statistics

    var statistics: Statistics { store.tally.statistics }

    private var answers: Int { store.suggestions.values.count { [.kept, .saved, .rejected].contains($0.state) } }

    var shouldAskAboutStatistics: Bool { statistics.shouldAsk(decisions: answers) }

    /// Whether the user knows the app well enough to be asked about the other settings.
    var mayAskAboutSettings: Bool { answers >= Proposals.statisticsAskAfter }

    /// A no deletes what hasn't been sent.
    func allowStatistics(_ yes: Bool) throws {
        var tally = store.tally
        tally.statistics = tally.statistics.choosing(yes)
        if !yes { tally.triedAt = nil }
        try store.save(tally)
    }

    /// Sends what has been counted, if the user said yes and a week has passed. It tries once a day at most,
    /// and nothing is taken out of the count unless `post` says that it was received.
    /// `rightAway` doesn't wait for any of that, but still needs the yes. It is only for test builds (LATE-72).
    func sendStatistics(from platform: Report.Platform, app: String, rightAway: Bool = false, post: @Sendable (Report) async -> Bool) async throws {
        let start = seconds
        // A clock that was set back must not stop it for good.
        let hasJustTried = store.tally.triedAt.map { (0..<86_400).contains(start - $0) } ?? false
        let isTime = rightAway ? statistics.choice == true && !statistics.edits.isEmpty : !hasJustTried && statistics.isDue(now: start)
        guard !isSending, isTime else { return }
        isSending = true
        defer { isSending = false }

        var tally = store.tally
        tally.triedAt = start
        try store.save(tally)
        let report = Report(statistics, platform: platform, app: app)
        guard await post(report) else { return }
        // The user may have answered more, or turned it off, in the meantime.
        tally = store.tally
        tally.statistics = tally.statistics.sent(report, now: seconds)
        try store.save(tally)
    }

    private func nextCopy() -> (suggestion: Suggestion, photo: SuggestedPhoto)? {
        // In a series that is being looked at, those that are kept don't wait for the rest.
        for suggestion in store.suggestions.values where [.kept, .shown].contains(suggestion.state) {
            let kept = suggestion.photos.filter { $0.kept == true }
            let left = kept.filter { !store.isCopySaved($0.photo, in: suggestion.id) && !isToBeEdited($0, in: suggestion) }
            if let photo = left.first(where: { !failed.contains($0.photo) }) { return (suggestion, photo) }
            // If all copies are saved but the app was stopped before it noted that, any of them will do.
            if suggestion.state == .kept, let photo = kept.first, kept.allSatisfy({ store.isCopySaved($0.photo, in: suggestion.id) }) {
                return (suggestion, photo)
            }
        }
        return nil
    }

    private func saveCopy(_ next: (suggestion: Suggestion, photo: SuggestedPhoto)) async throws {
        let (suggestion, photo) = next
        if hasSameCopy(photo, in: suggestion) {
            if !store.isCopySaved(photo.photo, in: suggestion.id) { try store.markCopySaved(photo.photo, in: suggestion.id) }
        } else if !store.isCopySaved(photo.photo, in: suggestion.id) {
            let copyID: String?
            do {
                guard let id = await localID(photo.photo), let recipe = photo.recipe else { throw PhotoLibraryError.missing }
                let isFree = await mayDownload()
                let copy = try await fullSize(id, recipe, mayDownload: isFree)
                guard isKept(photo.photo, in: suggestion.id) else { return }   // the user has changed their mind
                copyID = try await library.save(copy, nextTo: id, recipe: recipe, mayDownload: isFree)
            } catch {
                if !(error is CancellationError) { copyProblems.insert(EditProblem.name(of: error)) }
                failed.insert(photo.photo)   // stays kept, and is tried again next time
                return
            }
            try store.markCopySaved(photo.photo, in: suggestion.id, as: copyID)
            if !isKept(photo.photo, in: suggestion.id) { _ = try await removeCopy(of: photo.photo, in: suggestion.id) }
        }
        try noteIfAllSaved(suggestion.id)
    }

    /// The developed photo as a file, made from the original.
    private func fullSize(_ id: String, _ recipe: Recipe, mayDownload: Bool) async throws -> Data {
        let original = try await library.original(of: id, mayDownload: mayDownload)
        let picture = if let moment = recipe.moment {
            try Picture(await library.frame(of: id, at: moment, mayDownload: mayDownload))
        } else {
            try Picture(file: original)
        }
        var depth: Depth?
        if recipe.touch?.kind == .bokeh {
            // As large as when the recipe was made. The photo itself has just been fetched.
            let image = try await self.picture(of: id, moment: recipe.moment, mayDownload: true)
            depth = try await self.depth(in: image, for: recipe)
        }
        let developed = try Renderer(picture, recipe, depth: depth).picture()
        // The original's HDR belongs to another moment than the frame.
        return try developed.file(detailsFrom: original, recipe: recipe.moment == nil ? recipe : nil, quality: 0.9)
    }

    // MARK: Editing the originals

    /// Until this says that the user is there to answer Photos, no original is edited. It goes for a round that is going on too.
    func photosMayAsk(_ mayAsk: @escaping @Sendable () async -> Bool) { self.mayAsk = mayAsk }

    /// Why some of the originals couldn't be edited, in the series he is at or was at last. Empty if all went well.
    var editAccount: String { problemsWithThese.sorted().joined(separator: ", ") }

    /// How many originals Photos showed as edited, of those it was given last. Nil if it was given none.
    private(set) var editsSeen: String?

    /// Tells which find he is editing the originals of and how far he is, and nil when he is done with it.
    func tellAboutEdits(_ tell: @escaping @Sendable (String, Editing?) async -> Void) { tellAboutEdit = tell }

    /// If the app was stopped while Photos asked, the user may have said yes. Then the photos are not to be edited again.
    private func settleInterrupted() async throws {
        guard library.isAllowed else { return }
        for (id, photos) in store.asking {
            var done: Set<String> = []
            for photo in photos where !store.isCopySaved(photo, in: id) {
                if let local = await localID(photo), await library.hasOwnEdit(local) { done.insert(photo) }
            }
            if store.suggestions[id] != nil, !done.isEmpty {
                try store.markEdited(done, in: id)
                if store.suggestions[id]?.state == .kept { try noteIfAllSaved(id) }
            }
            try store.markAsking([], in: id)
        }
    }

    private func isToBeEdited(_ photo: SuggestedPhoto, in suggestion: Suggestion) -> Bool {
        chosenSaving() == .edit && copyInstead[photo.photo] == nil && !hasSameCopy(photo, in: suggestion)
    }

    /// The kept photos of a suggestion whose originals are to be edited. Photos asks about each change, so those in a series that is being
    /// looked at wait until the user is done with it, and are then edited together.
    private func nextEdits() -> (suggestion: Suggestion, photos: [SuggestedPhoto])? {
        for suggestion in store.suggestions.values where suggestion.state == .kept || suggestion.state == .shown && suggestion.id != openID {
            let photos = suggestion.photos.filter {
                $0.kept == true && !store.isCopySaved($0.photo, in: suggestion.id) && !failed.contains($0.photo) && isToBeEdited($0, in: suggestion)
            }
            if !photos.isEmpty { return (suggestion, photos) }
        }
        return nil
    }

    private func edit(_ photos: [SuggestedPhoto], in suggestion: Suggestion) async throws {
        do {
            try await makeAndEdit(photos, in: suggestion)
        } catch {
            await tellAboutEdit(suggestion.id, nil)
            throw error
        }
        await tellAboutEdit(suggestion.id, nil)
    }

    private func makeAndEdit(_ photos: [SuggestedPhoto], in suggestion: Suggestion) async throws {
        editsSeen = nil
        problemsWithThese = []
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let isFree = await mayDownload()
        var ready: [String: DevelopedPhoto] = [:]
        for (index, photo) in photos.enumerated() {
            await tellAboutEdit(suggestion.id, .developing(index + 1, of: photos.count))
            do {
                guard let id = await localID(photo.photo), let recipe = photo.recipe else { throw PhotoLibraryError.missing }
                let answer = try await library.mayEdit(id, mayDownload: isFree)
                if answer == .overUsersEdit, !store.isWarned(photo.photo, in: suggestion.id) {
                    copyInstead[photo.photo] = .notWarned
                    continue
                }
                guard [.yes, .overUsersEdit].contains(answer) else {
                    copyInstead[photo.photo] = .cannotEdit
                    continue
                }
                let file = folder.appending(path: "\(ready.count).heic")
                try await fullSize(id, recipe, mayDownload: isFree).write(to: file)
                ready[photo.photo] = DevelopedPhoto(id: id, file: file, recipe: recipe)
            } catch {
                note("not developed: " + EditProblem.name(of: error))
                failed.insert(photo.photo)   // stays kept, and is tried again next time
            }
        }
        // The user may have changed their mind, or left, while they were made.
        ready = ready.filter { isKept($0.key, in: suggestion.id) }
        guard !ready.isEmpty, await mayAsk() else { return }
        // One that has the app's edit already would look the same after a yes and after a no. To edit it again does no harm.
        var fresh: Set<String> = []
        for (photo, developed) in ready where await !library.hasOwnEdit(developed.id) { fresh.insert(photo) }
        try store.markAsking(fresh, in: suggestion.id)
        let edited: Set<String>, tell = tellAboutEdit, library = library, photos = Array(ready.values)
        let work = Task {
            try await library.edit(photos, mayDownload: isFree) { stage in
                await tell(suggestion.id, stage)
            } onProblem: { [weak self] problem in
                await self?.note(problem)
            }
        }
        editing = work
        defer { editing = nil }
        do {
            edited = try await work.value
        } catch {
            try store.markAsking([], in: suggestion.id)
            note("no from Photos: " + EditProblem.name(of: error))
            // Most likely a no. They did want to keep them, and a copy needs no permission.
            for photo in ready.keys { copyInstead[photo] = work.isCancelled ? .askedFor : .notAllowed }
            return
        }
        let done = Set(ready.filter { edited.contains($0.value.id) }.keys)
        editsSeen = "\(done.count)/\(ready.count)"
        for photo in ready.keys where !done.contains(photo) {
            failed.insert(photo)
            notEdited[photo] = now()
        }
        try store.markEdited(done, in: suggestion.id)
        for photo in done where !isKept(photo, in: suggestion.id) { _ = try await removeCopy(of: photo, in: suggestion.id) }
        try noteIfAllSaved(suggestion.id)
    }

    private func note(_ problem: String) {
        editProblems.insert(problem)
        problemsWithThese.insert(problem)
    }

    private func noteIfAllSaved(_ id: String) throws {
        // It may have been decided while the copy was made.
        guard let suggestion = store.suggestions[id] else { return }
        let kept = suggestion.photos.filter { $0.kept == true }
        if kept.allSatisfy({ store.isCopySaved($0.photo, in: suggestion.id) }), let saved = suggestion.saved(now: seconds) {
            try store.save(saved)
        }
    }

    private func localID(_ stable: String) async -> String? {
        if let id = localIDs[stable] { return id }
        let id = await library.ids(forStable: [stable])[stable]
        localIDs[stable] = id
        return id
    }

    private var seconds: Int64 { Int64(now().timeIntervalSince1970) }

    /// Photos doesn't tell apps which time zone a photo was taken in, so this uses the phone's own at that date.
    private func moment(_ date: Date) -> Moment {
        Moment(seconds: Int64(date.timeIntervalSince1970), offset: TimeZone.current.secondsFromGMT(for: date))
    }

    // MARK: Measuring the library, only in test builds (LATE-84)

    /// The whole library, with what is known about the photos that have been looked at.
    func libraryFacts() async -> [PhotoFacts] {
        await library.photos().map { photo in
            let seen = store.surveyed[photo.id]
            return PhotoFacts(
                id: photo.id, taken: moment(photo.taken), latitude: photo.latitude, longitude: photo.longitude,
                look: seen?.look, isScreenshot: photo.isScreenshot, isDocument: seen?.isDocument ?? false
            )
        }
    }

    // MARK: One more round, only in test builds (LATE-72)

    enum Round: Equatable, Sendable {
        case looking, developing(String)
        case found(String), nothing
        /// Something was picked, but not every photo in it could be fetched. A later round tries again.
        case notReady
        /// The phone got hot, or something went wrong.
        case stopped

        var isOver: Bool {
            switch self {
            case .looking, .developing: false
            case .found, .nothing, .notReady, .stopped: true
            }
        }
    }

    private var round = Round.stopped

    /// Makes one new suggestion right away, however many there are. Work that is going on makes it on the way.
    func oneMoreRound(onStep: @Sendable (Step) async -> Void = { _ in }) async -> Round {
        round = .looking
        while !round.isOver {
            if isWorking {
                if (try? await Task.sleep(for: .milliseconds(200))) == nil { round = .stopped }
            } else {
                await work(onlyRound: true, onStep: onStep)
                if !round.isOver { round = .stopped }
            }
        }
        return round
    }

    /// Nil if there is no such round, or the next step is to develop what it picked.
    private func stepOfRound() async throws -> Step? {
        switch round {
        case .found, .nothing, .notReady, .stopped: return nil
        case .developing(let id):
            let photos = store.suggestions[id]?.photos ?? []
            if photos.contains(where: { $0.recipe == nil && !failed.contains($0.photo) }) { return nil }
            round = !photos.isEmpty && photos.allSatisfy { $0.recipe != nil } ? .found(id) : .notReady
            return .planned
        case .looking:
            let next = await next()
            if next.photos.isEmpty || store.surveyed.count >= Self.looksBeforePlanning {
                if try await plan() { return .planned }
            }
            if !next.photos.isEmpty { return .looked(try await look(at: next.photos, mayFetch: next.mayFetch)) }
            round = .nothing
            return .planned
        }
    }
}
