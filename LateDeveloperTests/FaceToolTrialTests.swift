import Foundation
import Testing
@testable import LateDeveloper

/// The page that tries Apple's tool on a real phone goes away again (LATE-127), and so do these.
@MainActor
struct FaceToolTrialTests {
    private struct Broken: Error {}
    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)

    @Test func itRunsOnceNowAndOnceInEachKindOfBackgroundRun() async {
        let trial = FaceToolTrial(folder: folder) { { _, _ in 1 } }
        await trial.continueInBackground(.refresh)
        #expect(trial.runs.isEmpty)   // not before the user has started it
        await trial.start()
        #expect(trial.isWaiting)
        for _ in 0..<2 {
            await trial.continueInBackground(.refresh)
            await trial.continueInBackground(.processing)
        }
        #expect(trial.runs.map(\.place) == [.processing, .refresh, .open])
        #expect(trial.runs.allSatisfy { $0.outcome == .finished && $0.faces == FaceToolTrial.times && $0.errors == 0 })
        #expect(!trial.isWaiting)
        #expect(FaceToolTrial(folder: folder) { { _, _ in 1 } }.runs == trial.runs)
    }

    @Test func aStopOfTheAppIsSeenAfterwardsAndIsNotTriedAgain() async {
        let folder = folder, stopped = URL.temporaryDirectory.appending(path: UUID().uuidString)
        await FaceToolTrial(folder: folder) {
            { time, _ in
                // What is on disk when the app stops the fourth time.
                if time == 3 { try FileManager.default.copyItem(at: folder, to: stopped) }
                return 1
            }
        }.start()
        let next = FaceToolTrial(folder: stopped) { { _, _ in Issue.record("asked"); return 1 } }
        #expect(next.runs.map(\.outcome) == [.stopped])
        #expect(next.runs.first?.answers == 3)
        await next.continueInBackground(.processing)
        #expect(next.runs.count == 1)
    }

    @Test func anOrdinaryErrorIsCounted() async {
        let trial = FaceToolTrial(folder: folder) { { time, _ in
            if time < 5 { throw Broken() }
            return 1
        } }
        await trial.start()
        #expect(trial.runs.first?.errors == 5)
        #expect(trial.runs.first?.answers == FaceToolTrial.times - 5)
        #expect(trial.runs.first?.outcome == .finished)
    }

    @Test func thePortraitIsInTheApp() {
        #expect(Bundle.main.url(forResource: "face-tool-trial", withExtension: "jpg") != nil)
    }
}
