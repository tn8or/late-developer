import Photos
import Rules
import SwiftUI
import Testing
@testable import LateDeveloper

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
        #expect(plan.update(now: at(10), hasSomethingReady: true) == .tell(at: at(10).seconds + 2))
        #expect(plan.update(now: at(10), hasSomethingReady: true) == .keep)   // on its way
        #expect(plan.update(now: at(12), hasSomethingReady: true) == .tell(at: at(8, day: 1).seconds))
        #expect(plan.update(now: at(13), hasSomethingReady: true) == .keep)
    }

    @Test func mentionsTheSameOneOnlyOnce() {
        var plan = TellingPlan()
        let first = at(1).seconds, second = at(1, day: 3).seconds
        #expect(plan.update(now: at(1), hasSomethingReady: true, newest: first) == .tell(at: at(8).seconds))
        #expect(plan.update(now: at(7), hasSomethingReady: true, newest: first) == .keep)
        #expect(plan.update(now: at(9), hasSomethingReady: true, newest: first) == .keep)
        #expect(plan.update(now: at(12, day: 2), hasSomethingReady: true, newest: first) == .keep)
        #expect(plan.planned == nil)
        #expect(plan.update(now: at(2, day: 3), hasSomethingReady: true, newest: second) == .tell(at: at(8, day: 3).seconds))
    }

    @Test func waitsForTheMorning() {
        var plan = TellingPlan()
        #expect(plan.update(now: at(23), hasSomethingReady: true) == .tell(at: at(8, day: 1).seconds))
    }

    @Test func aPlanIsDroppedWhenThereIsNothingLeftToShow() {
        var plan = TellingPlan()
        #expect(plan.update(now: at(23), hasSomethingReady: true) != .keep)
        #expect(plan.update(now: at(23), hasSomethingReady: false) == .cancel)
        #expect(plan.update(now: at(23), hasSomethingReady: false) == .keep)
        // It never went out, so it doesn't count.
        #expect(plan.update(now: at(9, day: 1), hasSomethingReady: true) == .tell(at: at(9, day: 1).seconds + 2))
    }
}

struct FoundTests {
    private let now = Moment(seconds: 1_798_286_400, offset: 0)   // 26 December 2026

    @Test func splitsTheWordsForASeries() {
        let taken = Moment(seconds: 1_798_286_400 - 160 * 86_400, offset: 0)
        let found = Found(kind: .trip, taken: taken, now: now, count: 5, recipe: nil, in: .english)
        #expect(found.title == "Found that trip from last July.")
        #expect(found.line == "Five of them.")
        let danish = Found(kind: .trip, taken: taken, now: now, count: 5, recipe: nil, in: .danish)
        #expect(danish.title == "Fandt den der tur fra sidste juli.")
        #expect(danish.line == "Fem billeder.")
    }

    @Test func saysNothingAboutADateItDoesNotKnow() {
        #expect(Found(kind: .single, taken: nil, now: now, count: 1, recipe: nil, in: .english).title == "Found one.")
    }
}

@MainActor
struct DarkroomModelTests {
    @Test func whatIsAskedDependsOnTheAnswerAboutPhotos() {
        #expect(DarkroomModel(darkroom: nil, access: { .notDetermined }).screen == .welcome)
        #expect(DarkroomModel(darkroom: nil, access: { .denied }).screen == .refused)
        #expect(DarkroomModel(darkroom: nil, access: { .limited }).screen == .nothing)
    }
}

@MainActor
struct FilmRowTests {
    @Test(arguments: [[4.0 / 3], [3.0 / 4, 3.0 / 4], [4.0 / 3, 3.0 / 4, 4.0 / 3], [4.0, 4.0 / 3, 1.0, 3.0 / 4]])
    func wholePhotosFitBesideEachOther(shapes: [Double]) {
        let shapes = shapes.map { CGFloat($0) }
        for offered in [0, 80, 500] as [CGFloat] {
            let height = FilmRow.height(shapes: shapes, width: 327, offered: offered)
            let width = shapes.reduce(0) { $0 + $1 * height } + 8 * CGFloat(shapes.count - 1)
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

#if os(iOS)
/// What is between the status bar and the bottom edge on iPhone SE, 13 mini and 16.
@MainActor
struct FittingTests {
    @Test(arguments: [CGSize(width: 375, height: 647), CGSize(width: 375, height: 728), CGSize(width: 393, height: 759)], ["en-GB", "da"])
    func theScreensWithDodgeFitWithoutScrolling(size: CGSize, language: String) async throws {
        let model = DarkroomModel(darkroom: nil, access: { .notDetermined })
        let suggestion = try #require(Suggestion.binned("a")), series = try ready(["a", "b", "c", "d", "e"])
        // Long words: September 2022, seen in December 2026.
        let isDanish = language == "da"
        var long = Found(
            kind: .single, taken: Moment(seconds: 1_663_243_200, offset: 0), now: Moment(seconds: 1_798_286_400, offset: 0),
            count: 1, recipe: nil, in: isDanish ? .danish : .english
        )
        #expect(long.title == (isDanish ? "Fandt et billede fra september 2022." : "Found one from September 2022."))
        long.line = isDanish
            ? "Lysnede skyggerne, gjorde det lidt varmere og rettede det op." : "Lifted the shadows, warmed it a touch and straightened it up."
        let screens: [(String, AnyView)] = [
            ("welcome", AnyView(WelcomeScreen(model: model))), ("refused", AnyView(RefusedScreen())),
            ("working", AnyView(WorkingScreen(model: model))), ("nothing", AnyView(NothingScreen(model: model))),
            ("done", AnyView(DoneScreen(suggestion: suggestion, model: model))),
            ("found", AnyView(FoundScreen(suggestion: suggestion, model: model, words: long))),
            ("found a series", AnyView(FoundScreen(suggestion: series, model: model, words: long))),
        ]
        for (name, screen) in screens {
            let scroll = try await shown(screen.environment(\.locale, Locale(identifier: language)), size: size)
            #expect(scroll.contentSize.height > size.height - 1, "\(name) fills the screen")
            #expect(scroll.contentSize.height < size.height + 1, "\(name) in \(language)")
        }
    }

    private func ready(_ photos: [String]) throws -> Suggestion {
        let recipe = Recipe(balance: .none, style: StyleName.muted.style)
        return try photos.reduce(Suggestion(id: "series", kind: .trip, photos: photos, now: 0, device: "test")) { suggestion, photo in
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
