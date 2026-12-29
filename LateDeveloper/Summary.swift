import Foundation

/// The answer to the question the test asks: does the app get enough time?
struct Summary: Equatable {
    static let goodDay: TimeInterval = 10 * 60

    var days = 0            // days from the first entry to now, both included
    var goodDays = 0        // days with at least ten minutes of running
    var longest: TimeInterval = 0
    var secondsInCar: TimeInterval = 0
    var secondsElsewhere: TimeInterval = 0
    var secondsBySource: [WakeSource: TimeInterval] = [:]

    init(_ entries: [WakeEntry], now: Date, calendar: Calendar = .current) {
        let entries = entries.filter { $0.source != .open }
        guard let first = entries.map(\.start).min() else { return }
        let from = calendar.startOfDay(for: first)
        let to = calendar.startOfDay(for: now)
        days = max(0, calendar.dateComponents([.day], from: from, to: to).day ?? 0) + 1

        var perDay: [Date: TimeInterval] = [:]
        for entry in entries {
            perDay[calendar.startOfDay(for: entry.start), default: 0] += entry.activeSeconds
            secondsBySource[entry.source, default: 0] += entry.activeSeconds
            longest = max(longest, entry.activeSeconds)
            if entry.wasInCar {
                secondsInCar += entry.activeSeconds
            } else {
                secondsElsewhere += entry.activeSeconds
            }
        }
        goodDays = perDay.values.filter { $0 >= Self.goodDay }.count
    }
}

enum CSV {
    static func export(_ entries: [WakeEntry], from phone: Phone, timeZone: TimeZone = .current) -> String {
        let dates = ISO8601DateFormatter()
        dates.timeZone = timeZone
        let header = ["model", "ios", "start", "last_seen", "source", "outcome", "active_seconds", "longest_freeze_seconds",
                      "in_car", "battery_start", "battery_end", "power_start", "power_end",
                      "locked_start", "locked_end", "thermal_start", "thermal_end",
                      "low_power_mode", "audio_start", "audio_end",
                      "build", "photos_looked", "photos_developed", "photo_seconds", "detail"]
        let rows = entries.sorted { $0.start < $1.start }.map { e in
            [phone.model, e.startState.system ?? "",
             dates.string(from: e.start), dates.string(from: e.lastBeat), e.source.rawValue, e.outcome.rawValue,
             String(Int(e.activeSeconds)), String(Int(e.longestFreeze)), String(e.wasInCar),
             percent(e.startState.batteryLevel), percent(e.endState.batteryLevel),
             String(e.startState.onPower), String(e.endState.onPower),
             String(e.startState.locked), String(e.endState.locked),
             e.startState.thermal, e.endState.thermal, String(e.startState.lowPowerMode),
             e.startState.audioOutput, e.endState.audioOutput,
             e.build ?? "", number(e.work?.looked), number(e.work?.developed), number(e.work.map { Int($0.activeSeconds) }),
             e.detail ?? ""]
        }
        return ([header] + rows).map { $0.map(quote).joined(separator: ",") }.joined(separator: "\n") + "\n"
    }

    private static func percent(_ level: Double?) -> String {
        level.map { String(Int(($0 * 100).rounded())) } ?? ""
    }

    /// Empty if the run only counted time.
    private static func number(_ value: Int?) -> String { value.map(String.init) ?? "" }

    private static func quote(_ field: String) -> String {
        guard field.contains(where: { ",\"\n\r".contains($0) }) else { return field }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
