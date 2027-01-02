import Observation
import Photos
import Rules
import UserNotifications

/// What the screens show of the darkroom, and which screen it is.
@MainActor @Observable
final class DarkroomModel {
    enum Screen: Equatable {
        case welcome
        /// The user said no to photos, which only Settings can change.
        case refused
        /// A photo that was shared to the app is being developed, or could not be read.
        case taking, unreadable
        case found(Suggestion)
        case look(Suggestion)
        case done(Suggestion)
        /// A setting that the user hasn't decided on.
        case question(Setting)
        case working, nothing
        /// The next find is ready, but its time hasn't come.
        case drying
    }

    /// The one behind the app's window.
    static let shared = DarkroomModel(log: .shared)

    private(set) var suggestions: [Suggestion] = []
    private(set) var isWorking = false
    private(set) var verdicts = Verdicts(photos: [])
    /// The photos on screen whose copies are in the library, and those that couldn't be saved yet.
    private(set) var savedCopies: Set<String> = []
    private(set) var failedCopies: Set<String> = []
    /// Those that got a copy although the originals are to be edited.
    private(set) var copiedInstead: [String: CopyReason] = [:]
    private var unsaved: Darkroom.Unsaved?
    /// How far he is with editing the originals, and of which find.
    private var edit: (find: String, stage: Editing)?
    /// The same for the find on screen. Nil if he isn't at it.
    var editing: Editing? { edit?.find == openID ? edit?.stage : nil }
    /// Whether the answers on screen are final. Until then a binned photo can simply be put back.
    private(set) var isFinal = false
    private(set) var mayAskToNotify = false
    private(set) var statistics = Statistics()
    /// How far the user lets him go.
    private(set) var freedom: Freedom
    /// Whether what is kept becomes a copy or an edit of the original.
    private(set) var saving: Saving
    /// When today began, where the user is. What he says about yesterday has to be told again when it changes.
    private(set) var today = Calendar.current.startOfDay(for: .now)
    /// Nil if the darkroom doesn't look for anyone.
    let people: PeopleModel?

    /// The settings he asks about now, and how many they were when he began.
    private(set) var questions: [Setting] = []
    private(set) var questionCount = 0

    private var isAllowed: Bool
    private var wasAsked: Bool
    private var openID: String?
    private var upcoming: Darkroom.Upcoming?
    /// The find on the first screen. It stays for the whole visit, also if one with newer photos gets ready.
    private var frontID: String?
    private var isVisiting = false
    private var editEntry: WakeEntry?
    private var editStages: [String] = []
    /// Taken back from the bin or made by one more round, so it doesn't have to wait for its time.
    private var wantedID: String?
    private var isTaking = false
    private var couldNotRead = false
    private var hasMoreWork = false
    private let darkroom: Darkroom?
    private let log: WakeLog?
    private let reader = PictureReader()
    private let access: () -> PHAuthorizationStatus
    private static let askedToNotify = "askedToNotify"
    private let requestPhotos, requestNotifications: @MainActor () async -> Void
    private let defaults: UserDefaults

    init(darkroom: Darkroom? = .shared, log: WakeLog? = nil, defaults: UserDefaults = .standard,
         requestPhotos: @escaping @MainActor () async -> Void = { _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite) },
         requestNotifications: @escaping @MainActor () async -> Void = {
             _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
         },
         access: @escaping () -> PHAuthorizationStatus = { PHPhotoLibrary.authorizationStatus(for: .readWrite) }) {
        self.darkroom = darkroom
        self.log = log
        people = darkroom.flatMap { PeopleModel(darkroom: $0) }
        self.defaults = defaults
        self.access = access
        self.requestPhotos = requestPhotos
        self.requestNotifications = requestNotifications
        freedom = .chosen(in: defaults)
        saving = .chosen(in: defaults)
        onlyOnWiFi = WiFi.isRequired(in: defaults)
        isAllowed = [.authorized, .limited].contains(access())
        wasAsked = access() != .notDetermined
    }

    var screen: Screen {
        // These come from sharing, which works without access to the library.
        if isTaking { return .taking }
        if couldNotRead { return .unreadable }
        if let open = suggestions.first(where: { $0.id == openID }) { return verdicts.isDone ? .done(open) : .look(open) }
        guard isAllowed else { return wasAsked ? .refused : .welcome }
        if let setting = questions.first { return .question(setting) }
        if let wanted = suggestions.first(where: { $0.id == wantedID }), wanted.isReady(now: Int64(Date.now.timeIntervalSince1970)) {
            return .found(wanted)
        }
        if let find = front ?? next { return .found(find) }
        if round?.isOver == false { return .working }
        if upcoming != nil { return .drying }
        return isWorking ? .working : .nothing
    }

    /// Nil once it is answered or gone.
    private var front: Suggestion? {
        suggestions.first { $0.id == frontID && ($0.state == .shown || $0.isReady(now: Int64(Date.now.timeIntervalSince1970))) }
    }

    private var next: Suggestion? {
        if let upcoming, upcoming.isOpen { return upcoming.suggestion }
        // One that was seen but not answered waits until there is nothing new.
        return suggestions.first { $0.state == .shown }
    }

    /// What hangs up to dry until the next find's time comes.
    var line: [DarkroomTime.Hanging] { upcoming?.line ?? [] }

    /// Why the next find comes when it does.
    var mood: DarkroomTime.Mood { upcoming?.mood ?? .ordinary }

    /// Turned down lately enough to take back, newest first.
    var binned: [Suggestion] {
        let now = Int64(Date.now.timeIntervalSince1970)
        return suggestions.filter { $0.undone(now: now) != nil }.sorted { ($0.decidedAt ?? 0) > ($1.decidedAt ?? 0) }
    }

    // MARK: Work

    /// The app came to the front.
    func start() async {
        if !isVisiting { frontID = nil }
        isVisiting = true
        checkDay()
        checkAccess()
        Task { await darkroom?.sendStatistics() }
        // The answer can take a while, and until the work starts the screen says that there is nothing.
        Task { await checkNotifications() }
        askToNotifyOnce()
        await work()
    }

    /// The app can stay open past midnight, or come back another day or in another time zone.
    func checkDay(_ now: Date = .now) {
        let day = Calendar.current.startOfDay(for: now)
        if day != today { today = day }
    }

    /// The user is done with the app for now. The next visit may begin with another find.
    func leave() async {
        isVisiting = false
        await settle()
    }

    func ask() async {
        await requestPhotos()
        checkAccess()
        askToNotifyOnce()
        await work()
    }

    func askToNotify() async {
        await requestNotifications()
        await checkNotifications()
    }

    /// Also for someone who gave access to photos before the app asked by itself. After that there is only the button.
    private func askToNotifyOnce() {
        // Without photos there is nothing to tell about.
        guard isAllowed, !defaults.bool(forKey: Self.askedToNotify) else { return }
        defaults.set(true, forKey: Self.askedToNotify)
        Task { await askToNotify() }   // the work doesn't wait for the answer
    }

    private func checkNotifications() async {
        mayAskToNotify = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .notDetermined
    }

    private func checkAccess() {
        isAllowed = [.authorized, .limited].contains(access())
        wasAsked = access() != .notDetermined
    }

    private func work() async {
        guard let darkroom else { return }
        if !isAllowed, await darkroom.suggestions.isEmpty { return }   // nothing was shared either
        await darkroom.photosMayAsk { [weak self] in await self?.isVisiting ?? false }
        await darkroom.tellAboutEdits { [weak self] find, stage in await self?.note(stage, of: find) }
        hasMoreWork = true
        if isWorking { return }   // the round that is going on sees that there is more
        isWorking = true
        while hasMoreWork {
            hasMoreWork = false
            await refresh()
            await workAndLog(in: darkroom)
            await refresh()
        }
        isWorking = false   // with nothing to wait for since the last check, so no work is missed
    }

    /// Kept photos that wait to be saved, also from an earlier visit. Copies are soon made, so they only count once one has failed.
    var waiting: Darkroom.Unsaved? { unsaved.flatMap { saving == .edit || $0.hasFailed ? $0 : nil } }

    /// Whether Photos is asking about those that wait.
    var isAskingAboutWaiting: Bool { edit?.find == unsaved?.find && edit?.stage == .asking }

    /// Shows how it goes with the photos that wait.
    func openWaiting() async {
        guard openID == nil, let waiting else { return }
        verdicts = Verdicts(photos: waiting.photos, keep: Set(waiting.photos))
        isFinal = true
        openID = waiting.find
        await refresh()
    }

    private func note(_ stage: Editing?, of find: String) async {
        edit = stage.map { (find, $0) }
        await logEdit(stage)
    }

    /// Written at every stage, so the log tells how far he got also if the app is quit.
    private func logEdit(_ stage: Editing?) async {
        guard let log else { return }
        let now = Date.now
        var entry = editEntry ?? WakeEntry(source: .open, start: now, state: .current())
        if editEntry == nil { editStages = [] }
        let seconds = Int(now.timeIntervalSince(entry.start))
        switch stage {
        case .developing(let number, let all): editStages = ["developing \(number)/\(all) after \(seconds) s"]
        case .preparing(let number, let all, _): editStages = Array(editStages.prefix(1)) + ["preparing \(number)/\(all) after \(seconds) s"]
        case .asking: editStages.append("asking after \(seconds) s")
        case nil: editStages.append("over after \(seconds) s")
        }
        entry.beat(at: now, state: .current(), interval: max(now.timeIntervalSince(entry.lastBeat), 1))
        entry.detail = "editing originals: " + editStages.joined(separator: ", ")
        if stage == nil {
            entry.outcome = .finished
            if let seen = await darkroom?.editsSeen { entry.detail? += ", seen edited \(seen)" }
            let account = await darkroom?.editAccount ?? ""
            if !account.isEmpty {
                entry.detail? += "; " + account
                entry.problem = entry.detail
            }
        }
        editEntry = stage == nil ? nil : entry
        log.save(entry)
    }

    /// The newest run in which something went wrong, for the user to send to the developer.
    var newestProblem: WakeEntry? { log?.newestProblem }

    /// Tries those on screen that couldn't be saved again, right away.
    func tryAgain() async {
        guard let openID else { return }
        await darkroom?.retry(openID)
        await refresh()
        Task { await work() }
    }

    /// Copies of those on screen whose originals couldn't be edited.
    func takeCopies() async {
        guard let openID else { return }
        await darkroom?.giveCopies(of: openID)
        await refresh()
        Task { await work() }
    }

    /// The scheduler logs its own runs, so without this the log would miss what is made while the app is open.
    private func workAndLog(in darkroom: Darkroom) async {
        let tally = WorkTally()
        tally.start()
        var entry = WakeEntry(source: .open, start: .now, state: .current())
        entry.detail = await darkroom.work { step in
            await tally.add(step)
            await self.refresh()
            // The photo on the screen may be one of them.
            if step == .met, await self.openID != nil { await self.people?.refresh() }
        }
        entry.problem = await darkroom.roundProblem
        let end = Date.now
        entry.beat(at: end, state: .current(), interval: end.timeIntervalSince(entry.start))
        entry.work = tally.work
        entry.work?.activeSeconds = entry.activeSeconds
        entry.outcome = .finished
        // He looks in at every visit and answer, so one with nothing new to tell is left out.
        let didNothing = tally.work?.looked == 0 && tally.work?.developed == 0
        if didNothing, log?.entries.first(where: { $0.source == .open })?.detail == entry.detail { return }
        log?.save(entry)
    }

    /// Someone else may have worked in the darkroom.
    func refresh() async {
        guard let darkroom else { return }
        let upcoming = await darkroom.upcoming()
        let suggestions = await darkroom.suggestions
        statistics = await darkroom.statistics
        unsaved = await darkroom.unsaved
        let copies = if let openID { await darkroom.copies(of: openID) } else { (saved: Set<String>(), failed: Set<String>()) }
        savedCopies = copies.saved
        failedCopies = copies.failed
        copiedInstead = if let openID { await darkroom.copiedInstead(of: openID) } else { [:] }
        // Together, so the screen never shows one that was just answered.
        self.suggestions = suggestions
        self.upcoming = upcoming.flatMap { next in suggestions.contains(next.suggestion) ? next : nil }
        if front == nil { frontID = next?.id }
    }

    // MARK: A photo that was shared to the app

    func take(_ file: URL) async {
        await settle()   // answers on the screen it replaces
        openID = nil
        await darkroom?.close()
        couldNotRead = false
        isTaking = true
        defer { isTaking = false }
        do {
            guard let darkroom else { throw PhotoLibraryError.unreadable }
            let suggestion = try await darkroom.ask(for: Self.contents(of: file))
            await refresh()
            await open(suggestion)
        } catch {
            couldNotRead = true
        }
    }

    func dismissUnreadable() { couldNotRead = false }

    /// iOS leaves a copy in the app's inbox, which has done its job once it is read.
    @concurrent private static func contents(of file: URL) async throws -> Data {
        let isOutside = file.startAccessingSecurityScopedResource()
        defer { if isOutside { file.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: file)
        #if !os(macOS)   // on a Mac this is the user's own file
        let inbox = URL.documentsDirectory.appending(path: "Inbox").resolvingSymlinksInPath().path
        if file.resolvingSymlinksInPath().path.hasPrefix(inbox + "/") { try? FileManager.default.removeItem(at: file) }
        #endif
        return data
    }

    // MARK: The user's answers

    /// If there are new faces in it, he asks about them first.
    func open(_ suggestion: Suggestion) async {
        if await people?.ask(before: suggestion, then: { [weak self] in await self?.bringOut(suggestion) }) == true { return }
        await bringOut(suggestion)
    }

    private func bringOut(_ suggestion: Suggestion) async {
        try? await darkroom?.show(suggestion.id)
        await refresh()
        guard let shown = suggestions.first(where: { $0.id == suggestion.id }), shown.state == .shown else { return }
        verdicts = Verdicts(photos: shown.photos.map(\.photo), keep: Set(shown.photos.filter { $0.kept == true }.map(\.photo)))
        isFinal = false
        openID = shown.id
        await refresh()
    }

    /// Nil if it can't be told, or originals aren't to be edited.
    func mayEdit(_ photo: String) async -> MayEdit? { saving == .edit ? await darkroom?.mayEdit(photo) : nil }

    /// Those of the photos where keeping them means that the user's own edit goes.
    func overUsersEdit(_ photos: [String]) async -> Set<String> {
        var found: Set<String> = []
        for photo in photos where await mayEdit(photo) == .overUsersEdit { found.insert(photo) }
        return found
    }

    func markWarned(_ photos: Set<String>) async {
        if let openID { try? await darkroom?.markWarned(photos, in: openID) }
    }

    func show(_ index: Int) { verdicts.show(index) }
    func putOneBack() { verdicts.putOneBack() }

    func judge(keep: Bool) async {
        verdicts.judge(keep: keep)
        await saveKept()
    }

    func keepTheRest() async {
        verdicts.keepTheRest()
        await saveKept()
    }

    /// A photo is saved as soon as it is kept. If it is binned after that, its copy goes again.
    private func saveKept() async {
        if verdicts.isDone, verdicts.binned == 0 { return await settle() }   // nothing to regret
        guard let openID else { return }
        let stuck = (try? await darkroom?.keep(openID, verdicts.keep)) ?? []
        if openID == self.openID, !isFinal { for photo in stuck { verdicts.keep(photo) } }
        await refresh()
        if !verdicts.keep.isEmpty { Task { await work() } }
    }

    /// Makes the answers final. Without an answer for every photo it does nothing.
    func settle() async {
        guard let openID, verdicts.isDone, !isFinal else { return }
        isFinal = true
        try? await darkroom?.decide(openID, keep: verdicts.keep)
        await refresh()
        Task { await work() }
    }

    /// Back to the first screen. If there are photos left, those that are kept stay so, and he asks about the others again.
    func close() async {
        await settle()
        // A quiet moment: the answer is given, and there is no photo on screen.
        if questions.isEmpty { await findQuestions() }
        openID = nil
        await darkroom?.close()
        // Those that are kept halfway through a series were waiting for this.
        if saving == .edit, !isFinal, !verdicts.keep.isEmpty { Task { await work() } }
        // Not on top of each other.
        if questions.isEmpty { await people?.askOnTheWay() }
    }

    func allowStatistics(_ yes: Bool) async {
        try? await darkroom?.allowStatistics(yes)
        await refresh()
    }

    // MARK: The settings he asks about

    private func findQuestions() async {
        guard let darkroom, await darkroom.mayAskAboutSettings, !Setting.hasAsked(today, in: defaults) else { return }
        await people?.refresh()
        let asksAboutStatistics = await darkroom.shouldAskAboutStatistics
        let undecided = Setting.allCases.filter { setting in
            if setting.isSettled(in: defaults) { return false }
            return switch setting {
            case .original: !Saving.isChosen(in: defaults)
            case .people: people?.all.isOn == false
            case .moment: Freedom.isChoice && !Freedom.isChosen(in: defaults)
            case .login: Self.canOpenAtLogin
            case .statistics: asksAboutStatistics
            case .mobileData: Self.hasMobileData
            }
        }
        guard !undecided.isEmpty else { return }
        Setting.setAsked(today, in: defaults)
        questions = Array(undecided.prefix(Proposals.settingsAtOnce))
        questionCount = questions.count
    }

    private static var canOpenAtLogin: Bool {
        #if os(macOS)
        !LoginItem.shared.isOn
        #else
        false
        #endif
    }

    private static var hasMobileData: Bool {
        #if os(macOS)
        false
        #else
        true
        #endif
    }

    /// Does nothing if he is no longer asking about `setting`.
    func answer(_ setting: Setting, _ yes: Bool) async {
        guard questions.first == setting else { return }
        settle(setting)
        questions.removeFirst()
        switch setting {
        case .original: choose(yes ? .edit : .copy)
        case .people: if yes { await meetPeople() }
        case .moment: choose(yes ? Freedom.steady : .classic)
        case .login:
            #if os(macOS)
            if yes { LoginItem.shared.set(true) }
            #endif
        case .statistics: await allowStatistics(yes)
        case .mobileData: require(wiFi: !yes)
        }
    }

    /// The user has decided, so he doesn't ask.
    func settle(_ setting: Setting) { setting.settle(in: defaults) }

    /// Counts from the next round, which starts now. Photos that would look clearly different may come back.
    func choose(_ freedom: Freedom) {
        guard freedom.isReady else { return }
        freedom.choose(in: defaults)   // also when it is what it was, because then the user has decided
        guard freedom != self.freedom else { return }
        self.freedom = freedom
        Task { await work() }
    }

    /// Counts for what is saved from now on. What is saved already stays as it is.
    func choose(_ saving: Saving) {
        saving.choose(in: defaults)
        self.saving = saving
        Task { await work() }
    }

    /// Whether what he fetches by himself waits for Wi-Fi.
    private(set) var onlyOnWiFi: Bool

    func require(wiFi: Bool) {
        settle(.mobileData)
        WiFi.require(wiFi, in: defaults)
        onlyOnWiFi = wiFi
        if !wiFi { Task { await work() } }
    }

    /// The yes that everything about people and animals waits for. He begins right away.
    func meetPeople() async {
        await people?.turnOn()
        Task { await work() }
    }

    func undo(_ suggestion: Suggestion) async {
        wantedID = suggestion.id
        try? await darkroom?.undo(suggestion.id)
        await refresh()
        Task { await work() }
    }

    // MARK: Measuring the library, only in test builds (LATE-84)

    /// Empty without access to the photos.
    func libraryFacts() async -> [PhotoFacts] { isAllowed ? await darkroom?.libraryFacts() ?? [] : [] }

    // MARK: One more round, only in test builds (LATE-72)

    /// The one that was asked for, and then how it ended.
    private(set) var round: Darkroom.Round?

    func oneMoreRound() async {
        guard isAllowed, let darkroom, round?.isOver != false else { return }
        round = .looking
        let ended = await darkroom.oneMoreRound { _ in await self.refresh() }
        if case .found(let id) = ended { wantedID = id }
        await refresh()
        round = ended
    }

    func forgetRound() { if round?.isOver == true { round = nil } }

    // MARK: Statistics right away, only in test builds (LATE-72)

    /// Whether everything that was waiting has been received.
    func sendStatisticsNow() async -> Bool {
        await darkroom?.sendStatistics(rightAway: true)
        await refresh()
        return statistics.edits.isEmpty
    }

    // MARK: Pictures and words

    func found(_ suggestion: Suggestion) async -> Found? { await darkroom?.found(suggestion) }
    func dates(of suggestion: Suggestion) async -> [String: Date] { await darkroom?.dates(of: suggestion) ?? [:] }
    func after(_ photo: String, in suggestion: Suggestion, side: Int) async -> CGImage? {
        guard let file = await darkroom?.preview(of: photo, in: suggestion) else { return nil }
        return await reader.picture(in: file, longestSide: side)
    }
    /// The developed photo, sharp enough to zoom in on.
    func closeUp(_ photo: String, in suggestion: Suggestion) async -> CGImage? {
        try? await darkroom?.closeUp(of: photo, in: suggestion.id)
    }
    /// The same, for a photo that is larger on screen than its preview. It waits a moment first,
    /// so that a window being resized or a series being flipped through doesn't start one after another.
    func sharper(_ photo: String, in suggestion: Suggestion) async -> CGImage? {
        guard (try? await Task.sleep(for: .milliseconds(300))) != nil else { return nil }
        return await closeUp(photo, in: suggestion)
    }
    func before(_ photo: String, side: Int = Darkroom.previewSide) async -> CGImage? { try? await darkroom?.before(photo, side: side) }
}

/// Reads one picture at a time. A series would otherwise have all its pictures in memory at full size at once,
/// and the simulator's HEIC codec never finishes when it gets several.
private actor PictureReader {
    func picture(in file: URL, longestSide: Int) -> CGImage? { thumbnail(of: file, longestSide: longestSide) }
}

/// Kept on this device.
extension Freedom {
    private static let key = "freedom"

    static func chosen(in defaults: UserDefaults) -> Freedom { chosen(defaults.string(forKey: key)) }
    func choose(in defaults: UserDefaults) { defaults.set(rawValue, forKey: Self.key) }
    static func isChosen(in defaults: UserDefaults) -> Bool { defaults.string(forKey: key) != nil }
}

/// What happens to a photo that is kept. Only on iPhone, iPad and Mac, because Android has no way back to the original.
/// Why a photo got a copy although the user wants the originals edited.
enum CopyReason: Sendable {
    /// It isn't in the user's library, or can't be changed there.
    case cannotEdit
    /// The user has edited it, and wasn't told that the edit would go.
    case notWarned
    /// The user said no to Photos, or Photos wouldn't.
    case notAllowed
    /// The user asked for it, because the edit couldn't be made.
    case askedFor
}

enum Saving: String, Sendable {
    /// A new photo next to the original.
    case copy
    /// An edit of the original, which Photos can take back.
    case edit

    private static let key = "saving"

    static func chosen(in defaults: UserDefaults) -> Saving { defaults.string(forKey: key).flatMap(Saving.init) ?? .copy }
    static func isChosen(in defaults: UserDefaults) -> Bool { defaults.string(forKey: key) != nil }
    /// Kept on this device.
    func choose(in defaults: UserDefaults) { defaults.set(rawValue, forKey: Self.key) }
}
