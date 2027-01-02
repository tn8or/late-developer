import Foundation

extension WakeLog {
    /// The real log, or made-up entries when a debug build is launched with -sampleLog.
    static var forDisplay: WakeLog {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-sampleLog") { return sample }
        #endif
        return shared
    }

    #if DEBUG
    static let sample: WakeLog = {
        let log = WakeLog(folder: .temporaryDirectory.appending(path: UUID().uuidString))
        let desk = PhoneState(batteryLevel: 0.62, onPower: true, locked: true, thermal: "nominal",
                              lowPowerMode: false, audioOutput: "Speaker: Speaker", inCar: false)
        var car = desk
        car.locked = false
        car.thermal = "fair"
        car.audioOutput = "CarAudio: CarPlay"
        car.inCar = true

        @MainActor func add(_ source: WakeSource, hoursAgo: Double, minutes: Double, _ state: PhoneState, _ outcome: WakeOutcome, problem: String? = nil) {
            var entry = WakeEntry(source: source, start: .now.addingTimeInterval(-hoursAgo * 3600), state: state)
            entry.beat(at: entry.start.addingTimeInterval(minutes * 60), state: state, interval: 3600)
            entry.outcome = outcome
            entry.problem = problem
            log.save(entry)
        }
        add(.processing, hoursAgo: 49, minutes: 12, desk, .expired)
        add(.processing, hoursAgo: 26, minutes: 5, car, .expired)
        add(.refresh, hoursAgo: 3, minutes: 0.3, desk, .killed)
        add(.open, hoursAgo: 1, minutes: 2.2, desk, .finished, problem: "editing originals: developing 4/4 after 9 s, preparing 2/4 after 72 s, over after 135 s, seen edited 0/4; the Live Photo stood still after 42 frames, 1.7 of 1.8 s, photo 2 times, 4032x3024 to 3024x4032, and then the Live Photo stood still after 42 frames, 1.7 of 1.8 s, photo 2 times, video vide hvc1 1920x1440 0.00-1.80 s + soun lpcm 0.00-1.80 s + meta mebx 0.00-1.80 s, the Live Photo stood still after 50 frames, 2.0 of 2.1 s, photo 2 times, 4032x3024 to 2400x3200, and then the Live Photo stood still after 50 frames, 2.0 of 2.1 s, photo 2 times, video vide hvc1 1920x1440 0.00-2.10 s + soun lpcm 0.00-2.10 s + meta mebx 0.00-2.10 s")
        return log
    }()
    #endif
}
