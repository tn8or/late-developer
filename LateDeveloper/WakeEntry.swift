import Foundation

/// What got the app running.
enum WakeSource: String, Codable, CaseIterable {
    case processing   // BGProcessingTask: the long one, only on power
    case refresh      // BGAppRefreshTask: the short one
    case shortcut     // "Charger connected" automation in Shortcuts
    case unplugged    // "Charger disconnected" automation, a marker and not a run
}

enum WakeOutcome: String, Codable {
    case running
    case finished     // reached our own time limit
    case unplugged    // the charger was removed, so we stopped
    case expired      // iOS asked us to stop
    case killed       // the process vanished without a warning
    case failed       // the run never got going
    case marker
}

/// The state of the phone at one moment.
struct PhoneState: Codable, Equatable {
    var batteryLevel: Double?   // 0...1, nil when unknown
    var onPower: Bool
    var locked: Bool
    var thermal: String
    var lowPowerMode: Bool
    var audioOutput: String     // for example "CarAudio: CarPlay"
    var inCar: Bool             // the audio route is CarPlay
    var system: String?         // iOS version, nil in entries from the first build
}

/// One time the app was woken, updated while it runs.
struct WakeEntry: Codable, Identifiable, Equatable {
    var id: UUID
    var source: WakeSource
    var start: Date
    var lastBeat: Date
    var outcome: WakeOutcome
    var detail: String?
    var startState: PhoneState
    var endState: PhoneState
    /// Time we were really running. iOS can freeze the process mid-run, and that does not count.
    var activeSeconds: TimeInterval = 0
    var longestFreeze: TimeInterval = 0
    var wasOnPower: Bool
    var wasInCar: Bool

    init(id: UUID = UUID(), source: WakeSource, start: Date, state: PhoneState,
         outcome: WakeOutcome = .running, detail: String? = nil) {
        self.id = id
        self.source = source
        self.start = start
        self.lastBeat = start
        self.outcome = outcome
        self.detail = detail
        self.startState = state
        self.endState = state
        self.wasOnPower = state.onPower
        self.wasInCar = state.inCar
    }

    /// Records that we are still alive. A gap well above `interval` means that iOS froze us.
    mutating func beat(at now: Date, state: PhoneState, interval: TimeInterval) {
        let gap = max(0, now.timeIntervalSince(lastBeat))
        if gap > interval * 3 {
            longestFreeze = max(longestFreeze, gap)
        } else {
            activeSeconds += gap
        }
        lastBeat = now
        endState = state
        wasOnPower = wasOnPower || state.onPower
        wasInCar = wasInCar || state.inCar
    }

    /// The battery state can lag behind the automation, so only count a removed charger we have seen.
    var chargerWasRemoved: Bool { wasOnPower && !endState.onPower }
}
