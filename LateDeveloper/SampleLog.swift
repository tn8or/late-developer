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

        @MainActor func add(_ source: WakeSource, hoursAgo: Double, minutes: Double, _ state: PhoneState, _ outcome: WakeOutcome) {
            var entry = WakeEntry(source: source, start: .now.addingTimeInterval(-hoursAgo * 3600), state: state)
            entry.beat(at: entry.start.addingTimeInterval(minutes * 60), state: state, interval: 3600)
            entry.outcome = outcome
            log.save(entry)
        }
        add(.processing, hoursAgo: 49, minutes: 12, desk, .expired)
        add(.shortcut, hoursAgo: 26, minutes: 30, car, .finished)
        add(.unplugged, hoursAgo: 25, minutes: 0, desk, .marker)
        add(.shortcut, hoursAgo: 3, minutes: 0.5, desk, .killed)
        return log
    }()
    #endif
}
