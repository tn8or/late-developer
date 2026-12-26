let hour: Int64 = 3_600
let day: Int64 = 86_400

public struct CivilDate: Equatable, Sendable {
    public var year: Int
    public var month: Int
    public var day: Int
}

/// A point in time and the local offset from UTC there, both in seconds.
public struct Moment: Equatable, Sendable {
    public var seconds: Int64
    public var offset: Int

    public init(seconds: Int64, offset: Int = 0) {
        self.seconds = seconds
        self.offset = offset
    }

    /// Local days since 1 January 1970.
    public var day: Int64 { floorDiv(seconds + Int64(offset), 86_400) }
    var secondOfDay: Int64 { seconds + Int64(offset) - day * 86_400 }
    public var date: CivilDate { CivilDate(day: day) }

    /// The day of `today`'s anniversary that this is within three days of, or nil. This year doesn't count.
    func anniversary(of today: Moment) -> Int64? {
        let year = date.year
        return (year - 1...year + 1).filter { $0 < today.date.year }
            .map { CivilDate(year: $0, month: today.date.month, day: today.date.day).daysSince1970 }
            .first { abs(day - $0) <= 3 }
    }

    func isSameWeekEarlier(than today: Moment) -> Bool { anniversary(of: today) != nil }
}

private func floorDiv(_ a: Int64, _ b: Int64) -> Int64 { a >= 0 ? a / b : (a - b + 1) / b }

// Howard Hinnant's calendar algorithms: whole numbers only, so both platforms agree on every day.
extension CivilDate {
    init(day: Int64) {
        let z = day + 719_468
        let era = floorDiv(z, 146_097)
        let dayOfEra = z - era * 146_097
        let yearOfEra = (dayOfEra - dayOfEra / 1_460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
        let dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
        let shifted = (5 * dayOfYear + 2) / 153
        month = Int(shifted < 10 ? shifted + 3 : shifted - 9)
        year = Int(yearOfEra + era * 400) + (month <= 2 ? 1 : 0)
        self.day = Int(dayOfYear - (153 * shifted + 2) / 5 + 1)
    }

    /// 29 February in an ordinary year gives 1 March.
    var daysSince1970: Int64 {
        let shiftedYear = Int64(month <= 2 ? year - 1 : year)
        let era = floorDiv(shiftedYear, 400)
        let yearOfEra = shiftedYear - era * 400
        let shifted = Int64(month > 2 ? month - 3 : month + 9)
        let dayOfYear = (153 * shifted + 2) / 5 + Int64(day) - 1
        return era * 146_097 + yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear - 719_468
    }
}
