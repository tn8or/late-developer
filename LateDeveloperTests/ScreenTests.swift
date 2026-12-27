import Photos
import Rules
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
