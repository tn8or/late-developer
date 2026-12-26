/// The starting values from the design. shared-tests/proposals.json must say the same.
public enum Proposals {
    public static let seriesMin = 3
    public static let seriesMax = 7
    public static let seriesGoodEnough = 0.4
    public static let seriesWaitDays = 7
    public static let awayKilometres = 50.0
    public static let tripGapHours = 36
    public static let tripMaxDays = 30
    public static let eventGapHours = 3
    public static let eventMaxHours = 24
    public static let eventKilometres = 5.0
    public static let eventMinPhotos = 8
    /// A trip or an event is left alone this long after it ends.
    public static let restDays = 7
    public static let touchShare = 0.2
    public static let cropMinArea = 0.6
    /// For a subject that is very small in the photo.
    public static let cropMinAreaLost = 0.3
    public static let cropMinGain = 0.08
    /// Degrees. Less isn't noticed, more is probably on purpose.
    public static let straightenMin = 0.5
    public static let straightenMax = 8.0
    /// Degrees, by posts and walls. They are read less exactly than a horizon, but are never a slope.
    public static let uprightMin = 1.5
    public static let uprightMax = 10.0
    public static let maxWaiting = 14
    public static let expireDays = 30
    public static let undoDays = 30
    public static let returnDays = 365
    public static let quietFromHour = 22
    public static let quietToHour = 8
    /// Decisions before the app asks about anonymous statistics.
    public static let statisticsAskAfter = 10
    public static let statisticsDays = 7

    static let all: [String: Double] = [
        "seriesMin": Double(seriesMin), "seriesMax": Double(seriesMax), "seriesGoodEnough": seriesGoodEnough,
        "seriesWaitDays": Double(seriesWaitDays), "awayKilometres": awayKilometres, "tripGapHours": Double(tripGapHours),
        "tripMaxDays": Double(tripMaxDays), "eventGapHours": Double(eventGapHours), "eventMaxHours": Double(eventMaxHours),
        "eventKilometres": eventKilometres, "eventMinPhotos": Double(eventMinPhotos), "restDays": Double(restDays),
        "touchShare": touchShare, "cropMinArea": cropMinArea,
        "cropMinAreaLost": cropMinAreaLost, "cropMinGain": cropMinGain,
        "straightenMin": straightenMin, "straightenMax": straightenMax,
        "uprightMin": uprightMin, "uprightMax": uprightMax, "maxWaiting": Double(maxWaiting),
        "expireDays": Double(expireDays), "undoDays": Double(undoDays), "returnDays": Double(returnDays),
        "quietFromHour": Double(quietFromHour), "quietToHour": Double(quietToHour),
        "statisticsAskAfter": Double(statisticsAskAfter), "statisticsDays": Double(statisticsDays),
    ]
}
