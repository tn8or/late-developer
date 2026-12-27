import Foundation
import Testing
@testable import LateDeveloper

private let start = Date(timeIntervalSince1970: 1_800_000_000)

private func state(onPower: Bool = true, inCar: Bool = false) -> PhoneState {
    PhoneState(batteryLevel: 0.5, onPower: onPower, locked: true, thermal: "nominal",
               lowPowerMode: false, audioOutput: "", inCar: inCar, system: "27.0")
}

private func run(at date: Date, seconds: TimeInterval, inCar: Bool = false) -> WakeEntry {
    var entry = WakeEntry(source: .processing, start: date, state: state(inCar: inCar))
    entry.beat(at: date.addingTimeInterval(seconds), state: state(), interval: seconds)
    entry.outcome = .finished
    return entry
}

private func tempFolder() -> URL { .temporaryDirectory.appending(path: UUID().uuidString) }

struct EntryTests {
    @Test func frozenTimeIsNotCountedAsRunning() {
        var entry = WakeEntry(source: .shortcut, start: start, state: state())
        entry.beat(at: start.addingTimeInterval(10), state: state(), interval: 10)
        entry.beat(at: start.addingTimeInterval(610), state: state(), interval: 10)
        entry.beat(at: start.addingTimeInterval(620), state: state(), interval: 10)
        #expect(entry.activeSeconds == 20)
        #expect(entry.longestFreeze == 600)
    }

    @Test func lateBatteryStateIsNotARemovedCharger() {
        var entry = WakeEntry(source: .shortcut, start: start, state: state(onPower: false))
        #expect(!entry.chargerWasRemoved)
        entry.beat(at: start.addingTimeInterval(10), state: state(onPower: true), interval: 10)
        #expect(!entry.chargerWasRemoved)
        entry.beat(at: start.addingTimeInterval(20), state: state(onPower: false), interval: 10)
        #expect(entry.chargerWasRemoved)
    }
}

struct SummaryTests {
    @Test func splitsCarFromDeskAndCountsGoodDays() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let day = calendar.startOfDay(for: start).addingTimeInterval(8 * 3600)
        let summary = Summary([
            run(at: day, seconds: 400, inCar: true),
            run(at: day.addingTimeInterval(3600), seconds: 300),
            run(at: day.addingTimeInterval(86_400), seconds: 30),
        ], now: day.addingTimeInterval(2 * 86_400), calendar: calendar)
        #expect(summary.days == 3)
        #expect(summary.goodDays == 1)
        #expect(summary.longest == 400)
        #expect(summary.secondsInCar == 400)
        #expect(summary.secondsElsewhere == 330)
    }

    @Test func csvQuotesAwkwardFields() {
        var entry = run(at: start, seconds: 60)
        entry.detail = "Stopped, \"politely\""
        let lines = CSV.export([entry], from: Phone(model: "iPhone13,2"), timeZone: .gmt).split(separator: "\n")
        #expect(lines.count == 2)
        #expect(lines[1].hasPrefix("\"iPhone13,2\",27.0,2027-01-15T08:00:00Z,2027-01-15T08:01:00Z,processing,finished,60,0,"))
        #expect(lines[1].hasSuffix(",\"Stopped, \"\"politely\"\"\""))
    }
}

struct LogFileTests {
    @Test func entriesFromTheFirstBuildCanStillBeRead() throws {
        let entry = WakeEntry(source: .processing, start: start, state: state())
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(entry)) as? [String: Any])
        for key in ["startState", "endState"] {
            var old = try #require(json[key] as? [String: Any])
            #expect(old.removeValue(forKey: "system") != nil)
            json[key] = old
        }
        let read = try JSONDecoder().decode(WakeEntry.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(read.id == entry.id)
        #expect(read.startState.system == nil)
    }

    @Test func fileIsNamedAfterThePhone() {
        #expect(LogFile(phone: Phone(model: "iPhone13,2"), csv: "").name == "late-developer-iPhone13-2.csv")
    }
}

@MainActor
struct RecorderTests {
    #if os(iOS)   // the Mac has no such limit
    @Test func everyOtherProcessingRunStopsInTime() {
        var stoppedByIOS = run(at: start, seconds: 295)
        stoppedByIOS.outcome = .expired
        let stoppedInTime = run(at: start.addingTimeInterval(1800), seconds: 240)
        var refresh = WakeEntry(source: .refresh, start: start.addingTimeInterval(2400), state: state())
        refresh.outcome = .finished

        #expect(BackgroundScheduler.processingLimit(after: []) == 240)
        #expect(BackgroundScheduler.processingLimit(after: [refresh, stoppedByIOS]) == 240)
        #expect(BackgroundScheduler.processingLimit(after: [refresh, stoppedInTime, stoppedByIOS]) == 1800)
    }
    #endif

    @Test func unfinishedRunIsMarkedKilledOnNextLaunch() {
        let folder = tempFolder()
        let entry = WakeEntry(source: .processing, start: start, state: state())
        WakeLog(folder: folder).save(entry)
        #expect(WakeLog(folder: folder).entry(entry.id)?.outcome == .killed)
        #expect(WakeLog(folder: folder).entry(entry.id)?.outcome == .killed)
    }

    @Test func runsToItsLimit() async {
        let log = WakeLog(folder: tempFolder())
        let outcome = await WakeRecorder(log: log, interval: 0.05, state: { state() })
            .run(source: .processing, limit: 0.2)
        #expect(outcome == .finished)
        #expect(log.entries.first?.outcome == .finished)
    }

    @Test func photoWorkIsKeptApartFromCountingTime() async throws {
        let log = WakeLog(folder: tempFolder())
        let recorder = WakeRecorder(log: log, interval: 0.05, state: { state() })
        let outcome = await recorder.run(source: .processing, limit: 60, work: { tally in
            await tally.start()
            await tally.add(.looked(10))
            await tally.add(.developed)
        })
        let entry = try #require(log.entries.first)
        let work = try #require(entry.work)
        #expect(work.looked == 10)
        #expect(work.developed == 1)
        #expect(outcome == .finished, "it stops when the photos are done")
        let line = try #require(CSV.export([entry], from: Phone(model: "iPhone13,2")).split(separator: "\n").last)
        #expect(line.hasSuffix(",10,1,\(Int(work.activeSeconds)),"))

        await recorder.run(source: .processing, limit: 0.1)
        #expect(log.entries.first?.work == nil)
        #expect(CSV.export([try #require(log.entries.first)], from: Phone(model: "iPhone13,2")).hasSuffix(",,,,\n"))
    }

    @Test func entriesFromBeforePhotoWorkCanStillBeRead() throws {
        var entry = WakeEntry(source: .processing, start: start, state: state())
        entry.work = PhotoWork(looked: 3)
        var old = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(entry)) as? [String: Any])
        #expect(old.removeValue(forKey: "work") != nil)
        old.removeValue(forKey: "build")
        let read = try JSONDecoder().decode(WakeEntry.self, from: JSONSerialization.data(withJSONObject: old))
        #expect(read.work == nil && read.build == nil && read.id == entry.id)
    }

    @Test func cancellingIsLoggedAsStoppedByIOS() async {
        let log = WakeLog(folder: tempFolder())
        let recorder = WakeRecorder(log: log, interval: 0.05, state: { state() })
        let work = Task { await recorder.run(source: .processing, limit: 60) }
        try? await Task.sleep(for: .seconds(0.2))
        work.cancel()
        #expect(await work.value == .expired)
        #expect(log.entries.first?.outcome == .expired)
    }

    @Test func removingTheChargerStopsTheRun() async {
        let log = WakeLog(folder: tempFolder())
        var readings = 0
        let recorder = WakeRecorder(log: log, interval: 0.05, state: {
            readings += 1
            return state(onPower: readings < 3)
        })
        #expect(await recorder.run(source: .shortcut, limit: 60) == .unplugged)
    }

    @Test func aReasonIsKeptAndARunThatNeverStartedIsFailed() async {
        let log = WakeLog(folder: tempFolder())
        let recorder = WakeRecorder(log: log, interval: 0.05, state: { state() })
        let id = UUID()
        let work = Task { await recorder.run(id: id, source: .shortcut, limit: 0.3) }
        try? await Task.sleep(for: .seconds(0.1))
        recorder.explain(id, source: .shortcut, reason: "timeout")
        _ = await work.value
        #expect(log.entry(id)?.detail == "timeout")
        #expect(log.entry(id)?.outcome == .finished)

        let missing = UUID()
        recorder.explain(missing, source: .shortcut, reason: "refused")
        #expect(log.entry(missing)?.outcome == .failed)
    }
}

#if os(macOS)
@MainActor
struct MacSchedulerTests {
    private let log = WakeLog(folder: tempFolder())
    private var recorder: WakeRecorder { WakeRecorder(log: log, interval: 0.05, state: { state() }) }

    /// macOS throws if it is asked about a run that it didn't start, and then the run never ends.
    @Test(.timeLimit(.minutes(1))) func aRunThatTheAppStartsKeepsWorking() async {
        let outcome = await BackgroundScheduler().run(recorder: recorder, work: { tally in
            await tally.start()
            try? await Task.sleep(for: .seconds(0.5))
            await tally.add(.developed)
        })
        #expect(outcome == .finished)
        #expect(log.entries.first?.work?.developed == 1)
    }

    @Test(.timeLimit(.minutes(1))) func aRunStopsWhenTheMacIsNeeded() async {
        let outcome = await BackgroundScheduler().run(
            recorder: recorder, work: { _ in try? await Task.sleep(for: .seconds(30)) }, shouldStop: { true }
        )
        #expect(outcome == .expired)
    }
}
#endif
