import ImageIO
import Photos
import Rules
import SwiftUI
import Testing
import UniformTypeIdentifiers
@testable import LateDeveloper

private typealias Picture = Rules.Picture   // the Mac has an old type of the same name

struct VerdictsTests {
    @Test func goesRoundToTheOnesWithoutAnAnswer() {
        var verdicts = Verdicts(photos: ["a", "b", "c"])
        verdicts.show(1)
        verdicts.judge(keep: true)
        #expect(verdicts.current == 2)
        verdicts.judge(keep: false)
        #expect(verdicts.current == 0)
        #expect(!verdicts.isDone)
        verdicts.judge(keep: true)
        #expect(verdicts.isDone)
        #expect(verdicts.keep == ["a", "b"])
        #expect(verdicts.binned == 1)
    }

    @Test func puttingOneBackAsksAboutItAgain() {
        var verdicts = Verdicts(photos: ["a", "b", "c"])
        verdicts.judge(keep: false)
        verdicts.keepTheRest()
        #expect(verdicts.isDone)
        verdicts.putOneBack()
        #expect(verdicts.current == 0)
        #expect(verdicts.undecided == 1)
        #expect(verdicts.keep == ["b", "c"])
    }

    @Test func aSinglePhotoIsDoneAfterOneAnswer() {
        var verdicts = Verdicts(photos: ["a"])
        verdicts.judge(keep: false)
        #expect(verdicts.isDone && verdicts.keep.isEmpty)
    }
}

struct TellingPlanTests {
    /// 2027-01-15, at an hour in UTC.
    private func at(_ hour: Int, day: Int = 0) -> Moment { Moment(seconds: 1_799_971_200 + Int64(day * 24 + hour) * 3_600, offset: 0) }

    @Test func tellsOnceADay() {
        var plan = TellingPlan()
        #expect(plan.update(now: at(10), next: "a") == .tell(at: at(10).seconds + 2))
        #expect(plan.update(now: at(10), next: "a") == .keep)   // on its way
        #expect(plan.update(now: at(12), next: "a") == .tell(at: at(8, day: 1).seconds))
        #expect(plan.update(now: at(13), next: "a") == .keep)
    }

    @Test func mentionsTheSameOneOnlyOnce() {
        var plan = TellingPlan()
        #expect(plan.update(now: at(1), next: "first", onlyOnce: true) == .tell(at: at(8).seconds))
        #expect(plan.update(now: at(7), next: "first", onlyOnce: true) == .keep)
        #expect(plan.update(now: at(9), next: "first", onlyOnce: true) == .keep)
        #expect(plan.update(now: at(12, day: 2), next: "first", onlyOnce: true) == .keep)
        #expect(plan.planned == nil)
        #expect(plan.update(now: at(2, day: 3), next: "second", onlyOnce: true) == .tell(at: at(8, day: 3).seconds))
    }

    @Test func waitsUntilTheFindMayBeShown() {
        var plan = TellingPlan()
        #expect(plan.update(now: at(10), next: "a", opens: at(0, day: 1).seconds) == .tell(at: at(8, day: 1).seconds))
        // The user looked at one after midnight, so the next has to wait for another day.
        #expect(plan.update(now: at(1, day: 1), next: "b", opens: at(0, day: 2).seconds) == .tell(at: at(8, day: 2).seconds))
        // Something newer goes first, at the same time.
        #expect(plan.update(now: at(2, day: 1), next: "new", opens: at(0, day: 2).seconds) == .tell(at: at(8, day: 2).seconds))
        #expect(plan.update(now: at(3, day: 1), next: "new", opens: at(0, day: 2).seconds) == .keep)
    }

    @Test func aFullRollOfFilmBringsTheNewsForward() {
        var plan = TellingPlan()
        #expect(plan.update(now: at(9), next: "a", opens: at(0, day: 2).seconds) == .tell(at: at(8, day: 2).seconds))
        #expect(plan.update(now: at(12), next: "a", opens: at(13).seconds) == .tell(at: at(13).seconds))
        #expect(plan.update(now: at(12), next: "a", opens: at(13).seconds) == .keep)
    }

    @Test func waitsForTheMorning() {
        var plan = TellingPlan()
        #expect(plan.update(now: at(23), next: "a") == .tell(at: at(8, day: 1).seconds))
    }

    @Test func aPlanIsDroppedWhenThereIsNothingLeftToShow() {
        var plan = TellingPlan()
        #expect(plan.update(now: at(23), next: "a") != .keep)
        #expect(plan.update(now: at(23), next: nil) == .cancel)
        #expect(plan.update(now: at(23), next: nil) == .keep)
        // It never went out, so it doesn't count.
        #expect(plan.update(now: at(9, day: 1), next: "a") == .tell(at: at(9, day: 1).seconds + 2))
    }
}

struct FoundTests {
    private let now = Moment(seconds: 1_798_286_400, offset: 0)   // 26 December 2026

    @Test func splitsTheWordsForASeries() {
        let taken = Moment(seconds: 1_798_286_400 - 160 * 86_400, offset: 0)
        let found = Found(kind: .trip, taken: taken, now: now, count: 5, in: .english)
        #expect(found.title == "Found that trip from last July.")
        #expect(found.line == "Five of them.")
        let danish = Found(kind: .trip, taken: taken, now: now, count: 5, in: .danish)
        #expect(danish.title == "Fandt den der tur fra sidste juli.")
        #expect(danish.line == "Fem billeder.")
    }

    @Test func onlyTheAppItselfSaysYesterday() {
        let yesterday = Moment(seconds: now.seconds - 86_400, offset: 0)
        #expect(Found(kind: .single, taken: yesterday, now: now, count: 1, in: .danish).title == "Fandt et billede fra i går.")
        // It can still be there the day after.
        #expect(Found(kind: .single, taken: yesterday, now: now, count: 1, in: .danish, stays: true).title == "Fandt et billede fra denne måned.")
    }

    @Test func saysNothingAboutADateItDoesNotKnow() {
        #expect(Found(kind: .single, taken: nil, now: now, count: 1, in: .english).title == "Found one.")
    }

    @Test func leavesItToThePhotoToShowWhatWasDone() {
        #expect(Found(kind: .single, taken: now, now: now, count: 1, in: .english).line == "")
    }
}

@MainActor
struct DarkroomModelTests {
    @Test func whatIsAskedDependsOnTheAnswerAboutPhotos() {
        #expect(DarkroomModel(darkroom: nil, access: { .notDetermined }).screen == .welcome)
        #expect(DarkroomModel(darkroom: nil, access: { .denied }).screen == .refused)
        #expect(DarkroomModel(darkroom: nil, access: { .limited }).screen == .nothing)
    }

    @Test func noticesANewDay() {
        let model = DarkroomModel(darkroom: nil, access: { .denied }), before = model.today
        model.checkDay(before.addingTimeInterval(3_600))
        #expect(model.today == before)
        model.checkDay(before.addingTimeInterval(30 * 3_600))
        #expect(model.today > before)
    }

    @Test(arguments: [PHAuthorizationStatus.authorized, .limited, .denied])
    func asksAboutNotificationsRightAfterAYesToPhotos(answer: PHAuthorizationStatus) async throws {
        let suite = "test-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var status = PHAuthorizationStatus.notDetermined, asked = 0
        let model = DarkroomModel(
            darkroom: nil, defaults: defaults, requestPhotos: { status = answer }, requestNotifications: { asked += 1 }, access: { status }
        )
        await model.start()
        try await Task.sleep(for: .milliseconds(100))   // nothing waits for the answer
        #expect(asked == 0)
        await model.ask()
        await model.start()   // the app comes back to the front after the question about photos
        try await Task.sleep(for: .milliseconds(100))
        #expect(asked == (answer == .denied ? 0 : 1))
    }

    @Test func asksSomeoneWhoAlreadyHadTheAppOnce() async throws {
        let suite = "test-\(UUID().uuidString)", defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var asked = 0
        for _ in 0..<2 {   // opened twice
            let model = DarkroomModel(darkroom: nil, defaults: defaults, requestNotifications: { asked += 1 }, access: { .authorized })
            await model.start()
            await model.start()
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(asked == 1)
    }
}

@MainActor
struct FilmRowTests {
    /// Width divided by height: wide, upright, both, and with a panorama.
    nonisolated static let rows: [[CGFloat]] = [[1.33], [0.75, 0.75], [1.33, 0.75, 1.33], [4, 1.33, 1, 0.75]]

    @Test(arguments: rows)
    func wholePhotosFitBesideEachOther(shapes: [CGFloat]) {
        let offers: [CGFloat] = [0, 80, 500]
        let gaps: CGFloat = 8 * CGFloat(shapes.count - 1)
        for offered in offers {
            let height: CGFloat = FilmRow.height(shapes: shapes, width: 327, offered: offered)
            let width: CGFloat = shapes.reduce(0, +) * height + gaps
            #expect(height > 40 && height <= 100)
            #expect(width <= 327.01)
        }
    }

    @Test func theFramesGetLowerWhenThereIsLittleRoom() {
        #expect(FilmRow.height(shapes: [0.75, 0.75], width: 327, offered: 500) == 100)
        #expect(FilmRow.height(shapes: [0.75, 0.75], width: 327, offered: 80) == 80)
        #expect(FilmRow.height(shapes: [0.75, 0.75], width: 327, offered: 10) == 64)
    }
}

struct StagePlanTests {
    /// What is between the status bar and the bottom edge, or in the smallest and the usual window on a Mac.
    @Test(arguments: [CGSize(width: 375, height: 647), CGSize(width: 440, height: 860), CGSize(width: 460, height: 640), CGSize(width: 560, height: 820)])
    func phonesAndNarrowWindowsStayAsTheyWere(size: CGSize) {
        let plan = StagePlan(size)
        #expect(!plan.isBeside && plan.scale == 1 && plan.width == 520)
    }

    @Test func theWordsStandBesideTheArtWhereItIsWideAndLow() {
        #expect(StagePlan(CGSize(width: 1_133, height: 720)).isBeside)
        #expect(StagePlan(CGSize(width: 1_752, height: 1_300)).isBeside)
        #expect(!StagePlan(CGSize(width: 834, height: 1_150)).isBeside)
        #expect(!StagePlan(CGSize(width: 780, height: 560)).isBeside)
        #expect(!StagePlan(CGSize(width: 1_133, height: 720), mayStandBeside: false).isBeside)
    }

    @Test func theArtGrowsWithTheSpaceUpToAPoint() {
        let small = StagePlan(CGSize(width: 834, height: 1_150)).scale, large = StagePlan(CGSize(width: 1_032, height: 1_330)).scale
        #expect(small > 1.2 && large > small)
        #expect(StagePlan(CGSize(width: 5_000, height: 2_800)).scale == 2.4)
    }

    /// 1,600 by 1,200 pixels.
    @Test func onlyAPhotoWithTooFewPixelsIsDrawnAgain() throws {
        let image = try Picture(width: 1_600, height: 1_200, rgba: [UInt8](repeating: 255, count: 1_600 * 1_200 * 4)).image()
        #expect(!image.isShort(of: CGSize(width: 800, height: 600), scale: 2))
        #expect(!image.isShort(of: CGSize(width: 900, height: 675), scale: 2), "too little to see")
        #expect(image.isShort(of: CGSize(width: 1_000, height: 750), scale: 2))
        #expect(!image.isShort(of: CGSize(width: 1_000, height: 750), scale: 1))
    }
}

@MainActor
struct BeforeAndAfterTests {
    private let size = CGSize(width: 200, height: 150)
    nonisolated private static let crop = Crop(x: 0.1, y: 0.1, width: 0.8, height: 0.8, angle: -5)

    /// Sky over grass, leaning 5 degrees clockwise.
    nonisolated private static var leaning: Rules.Picture {
        Picture(width: 400, height: 300, rgba: (0..<300).flatMap { y in
            (0..<400).flatMap { x -> [UInt8] in
                Double(y) - 150 > (Double(x) - 200) * 0.0875 ? [150, 180, 120, 255] : [200, 220, 250, 255]
            }
        })
    }

    private func shown(_ after: Picture, position: Double) throws -> Picture {
        let view = try BeforeAndAfter(before: Self.leaning.image(), after: after.image(), position: position)
        let renderer = ImageRenderer(content: view.frame(width: size.width, height: size.height).background(.black))
        return try Picture(#require(renderer.cgImage))
    }

    nonisolated private static func green(_ picture: Picture, _ x: Int, _ y: Int) -> Int { Int(picture.rgba[(y * picture.width + x) * 4 + 1]) }

    /// How far down the grass begins, seen by its blue.
    nonisolated private static func horizon(_ picture: Picture, _ x: Int) -> Int {
        (0..<picture.height).first { picture.rgba[($0 * picture.width + x) * 4 + 2] < 185 } ?? picture.height
    }

    /// Turned, cropped and blurred at once.
    nonisolated static func developed() throws -> Rules.Picture {
        let blur = try JSONDecoder().decode(Touch.self, from: Data(#"{"kind": "bokeh", "strength": 0.01, "focus": 1}"#.utf8))
        let recipe = Recipe(balance: .none, style: .none, crop: crop, touch: blur)
        let depth = Depth(width: 4, height: 4, answer: (0..<16).map { [5, 6, 9, 10].contains($0) ? 1 : 0.1 })
        return Renderer(leaning, recipe, depth: depth).picture()
    }

    nonisolated static func expectStraight(_ picture: Rules.Picture) {
        let right = picture.width - 3, bottom = picture.height - 3
        for (x, y) in [(2, 2), (right, 2), (2, bottom), (right, bottom)] { #expect(green(picture, x, y) > 150, "no dark corner") }
        #expect(abs(horizon(picture, 2) - horizon(picture, right)) <= 3)
    }

    @Test func afterIsStraightAndFillsTheFrame() throws {
        try Self.expectStraight(shown(Self.developed(), position: 0))
    }

    @Test func beforeLeansWhenThePhotoWasTurned() throws {
        let before = try shown(Self.leaning, position: 1)
        #expect(Self.horizon(before, before.width - 3) - Self.horizon(before, 2) > 10)
        for x in [2, before.width - 3] { #expect(Self.green(before, x, 2) > 150 && Self.green(before, x, before.height - 3) > 150) }
    }

    @Test func beforeIsTheWholePhotoWhenItWasOnlyCropped() throws {
        let crop = Crop(x: 0.1, y: 0.3, width: 0.5, height: 0.5, angle: 0)
        let part = Renderer(Self.leaning, Recipe(balance: .none, style: .none, crop: crop)).picture()
        let before = try shown(part, position: 1), after = try shown(part, position: 0)
        // The grass begins halfway down the photo, and higher up in the part that was kept.
        for x in [2, before.width / 2, before.width - 3] {
            #expect(abs(Self.horizon(before, x) - Int(75 + (Double(x) - 100) * 0.0875)) <= 2)
            #expect(Self.horizon(before, x) - Self.horizon(after, x) > 10)
        }
    }
}

@MainActor
struct ZoomTests {
    private let space = CGSize(width: 400, height: 800)

    @Test func theWholePhotoIsInTheMiddleUntilItIsZoomed() {
        #expect(Zoom.fitted(4 / 3, in: space) == CGSize(width: 400, height: 300))
        #expect(Zoom.fitted(0.25, in: space) == CGSize(width: 200, height: 800))
        #if os(macOS)
        let view = ZoomScrollView(shape: 4 / 3), photo = view.photo
        view.frame.size = space
        view.layoutSubtreeIfNeeded()
        #expect(photo.frame.size == CGSize(width: 400, height: 300))
        #expect(view.contentView.bounds.origin.y == -250)
        view.magnification = 4
        #expect(view.contentView.bounds.size == CGSize(width: 100, height: 200))
        #expect(photo.frame.contains(view.contentView.bounds), "nothing but photo on the screen")
        #else
        let view = ZoomScrollView(shape: 4 / 3), photo = view.photo
        view.frame.size = space
        view.layoutIfNeeded()
        #expect(photo.frame == CGRect(x: 0, y: 250, width: 400, height: 300))
        view.zoomScale = 4
        view.layoutIfNeeded()
        #expect(photo.frame == CGRect(x: 0, y: 0, width: 1_600, height: 1_200))
        #endif
    }
}

#if os(macOS)
/// Two pictures of 50 MB are in memory while a photo is on the whole screen, so nothing may hold on to them afterwards.
@MainActor
@Suite(.timeLimit(.minutes(3)))
struct ClosedPhotoTests {
    @Observable final class Shown {
        var photo: CloseUp.Photo?
        @ObservationIgnored var sharpened = 0
    }

    private struct Room: View {
        @Bindable var shown: Shown
        let file: URL
        var body: some View {
            Color.black.closeUp(of: $shown.photo) { _ in CloseUp.Sharper { sharp() } before: { sharp() } }
        }

        private func sharp() -> CGImage? {
            shown.sharpened += 1
            return thumbnail(of: file, longestSide: Darkroom.closeUpSide)
        }
    }

    /// Closed with a click on Back, because the photos were let go of anyway when they were closed from code or with Escape.
    @Test func memoryStopsGrowingWhenPhotosAreClosed() async throws {
        let file = try Self.photo()
        defer { try? FileManager.default.removeItem(at: file) }
        let shown = Shown()
        let suggestion = Suggestion(id: "a", kind: .single, photos: ["a"], now: 0, device: "test")
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 600, height: 800), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Room(shown: shown, file: file))
        window.orderFront(nil)
        defer { window.close() }

        var megabytes: [Int] = []
        for opening in 1...12 {
            let small = try #require(thumbnail(of: file, longestSide: Darkroom.previewSide))
            shown.sharpened = 0
            shown.photo = CloseUp.Photo(id: "a", suggestion: suggestion, before: small, after: small)
            try await wait(until: "photo \(opening) is on the screen") { shown.sharpened >= 2 && window.contentView.flatMap(zoomView) != nil }
            // Time for the sharper one to be drawn.
            try await Task.sleep(for: .milliseconds(500))
            let view = try #require(window.contentView.flatMap(zoomView))
            view.magnification = 4
            try await Task.sleep(for: .milliseconds(300))
            try await clickBack(in: window)
            try await wait(until: "the click has closed photo \(opening)") { shown.photo == nil }
            try await Task.sleep(for: .milliseconds(700))
            megabytes.append(try footprint())
        }
        // Only memory counts: the emptied views themselves have been seen to stay on GitHub's Mac, without their pictures.
        // It goes up and down at first, and other tests use memory at the same time, so the lowest of a few are compared.
        // The seven openings between them left almost 700 MB behind when the photos weren't let go of.
        let early = try #require(megabytes[2..<5].min()), late = try #require(megabytes[9..<12].min())
        #expect(late - early < 300, "MB after each closing: \(megabytes)")
    }

    /// On a busy Mac the screen can be seconds behind.
    private func wait(until what: Comment, at place: SourceLocation = #_sourceLocation, _ isSo: () -> Bool) async throws {
        for _ in 0..<200 where !isSo() { try await Task.sleep(for: .milliseconds(50)) }
        let isDone = isSo()
        try #require(isDone, what, sourceLocation: place)
    }

    /// Through the queue, as from a mouse. Sent straight to the window, it doesn't show the fault.
    private func clickBack(in window: NSWindow) async throws {
        let back = CGPoint(x: 30, y: try #require(window.contentView).bounds.height - 26)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(
                with: type, location: back, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
            ))
            NSApp.postEvent(event, atStart: false)
            try await Task.sleep(for: .milliseconds(60))
        }
    }

    /// As large as the sharpest one the app shows.
    private static func photo() throws -> URL {
        let width = Darkroom.closeUpSide, height = width * 3 / 4, space = try #require(CGColorSpace(name: CGColorSpace.displayP3))
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ))
        let colours = [CGColor(red: 1, green: 0.8, blue: 0.2, alpha: 1), CGColor(red: 0.1, green: 0.2, blue: 0.6, alpha: 1)]
        let gradient = try #require(CGGradient(colorsSpace: space, colors: colours as CFArray, locations: nil))
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
        let file = URL.temporaryDirectory.appending(path: UUID().uuidString + ".heic")
        let destination = try #require(CGImageDestinationCreateWithURL(file as CFURL, UTType.heic.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), nil)
        try #require(CGImageDestinationFinalize(destination))
        return file
    }

    private func zoomView(in view: NSView) -> ZoomScrollView? {
        view as? ZoomScrollView ?? view.subviews.lazy.compactMap(zoomView).first
    }

    private func footprint() throws -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let isRead = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        try #require(isRead == KERN_SUCCESS)
        return Int(info.phys_footprint >> 20)
    }
}
#endif

#if os(iOS)
/// What is between the status bar and the bottom edge on iPhone SE, 13 mini and 16, and on iPads both ways and in a small window.
@MainActor
struct FittingTests {
    nonisolated static let sizes: [CGSize] = [
        CGSize(width: 375, height: 647), CGSize(width: 375, height: 728), CGSize(width: 393, height: 759),
        CGSize(width: 744, height: 1_089), CGSize(width: 1_133, height: 700), CGSize(width: 1_376, height: 988), CGSize(width: 820, height: 640),
    ]

    @Test(arguments: sizes, ["en-GB", "da"])
    func theScreensWithDodgeFitWithoutScrolling(size: CGSize, language: String) async throws {
        let model = DarkroomModel(darkroom: nil, access: { .notDetermined })
        let suggestion = try #require(Suggestion.binned("a")), series = try ready(["a", "b", "c", "d", "e"])
        // Long words: September 2022, seen in December 2026.
        let isDanish = language == "da"
        func words(_ kind: Suggestion.Kind, _ count: Int) -> Found {
            Found(
                kind: kind, taken: Moment(seconds: 1_663_243_200, offset: 0), now: Moment(seconds: 1_798_286_400, offset: 0),
                count: count, in: isDanish ? .danish : .english
            )
        }
        let long = words(.single, 1)
        #expect(long.title == (isDanish ? "Fandt et billede fra september 2022." : "Found one from September 2022."))
        let screens: [(String, AnyView)] = [
            ("welcome", AnyView(WelcomeScreen(model: model))), ("refused", AnyView(RefusedScreen())),
            ("working", AnyView(WorkingScreen(model: model))), ("nothing", AnyView(NothingScreen(model: model))),
            ("done", AnyView(DoneScreen(suggestion: suggestion, model: model))),
            ("found", AnyView(FoundScreen(suggestion: try ready(["a"], .single), model: model, words: long))),
            ("found a series", AnyView(FoundScreen(suggestion: series, model: model, words: words(.trip, 5)))),
        ]
        for (name, screen) in screens {
            let scroll = try await shown(screen.environment(\.locale, Locale(identifier: language)), size: size)
            #expect(scroll.contentSize.height > size.height - 1, "\(name) fills the screen")
            #expect(scroll.contentSize.height < size.height + 1, "\(name) in \(language)")
        }
    }

    private func ready(_ photos: [String], _ kind: Suggestion.Kind = .trip) throws -> Suggestion {
        let recipe = Recipe(balance: .none, style: StyleName.muted.style)
        return try photos.reduce(Suggestion(id: "series", kind: kind, photos: photos, now: 0, device: "test")) { suggestion, photo in
            try #require(suggestion.developed(photo, recipe: recipe, now: 0))
        }
    }

    private func shown(_ screen: some View, size: CGSize) async throws -> UIScrollView {
        let host = UIHostingController(rootView: screen.dynamicTypeSize(.large))
        host.safeAreaRegions = []
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.isHidden = false
        window.rootViewController?.view.addSubview(host.view)
        host.view.frame = CGRect(origin: .zero, size: size)
        host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        host.view.layoutIfNeeded()
        defer { window.isHidden = true }
        return try #require(scrollView(in: host.view))
    }

    private func scrollView(in view: UIView) -> UIScrollView? {
        view as? UIScrollView ?? view.subviews.lazy.compactMap(scrollView).first
    }
}
#endif

#if os(iOS)
@MainActor
struct MoreTests {
    /// The rows for test builds stayed away on the phone, though the check said yes.
    @Test func testBuildsHaveMoreRows() async throws {
        let model = DarkroomModel(darkroom: nil, access: { .notDetermined })
        let usual = try await rows(in: MoreView(model: model) { false }), testing = try await rows(in: MoreView(model: model) { true })
        #expect(usual > 0)
        #expect(testing > usual)
    }

    private func rows(in screen: some View) async throws -> Int {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: screen)
        window.isHidden = false
        defer { window.isHidden = true }
        // The check runs after the list is on screen.
        try await Task.sleep(for: .seconds(1))
        window.layoutIfNeeded()
        let list = try #require(list(in: window))
        return (0..<list.numberOfSections).reduce(0) { $0 + list.numberOfItems(inSection: $1) }
    }

    private func list(in view: UIView) -> UICollectionView? {
        view as? UICollectionView ?? view.subviews.lazy.compactMap(list).first
    }
}
#endif
