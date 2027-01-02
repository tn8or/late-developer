/// The starting values from the design. shared-tests/proposals.json must say the same.
public enum Proposals {
    /// How alike two have to look to be the same one. The numbers belong to the models.
    public static let personAlike = 0.38
    public static let animalAlike = 0.7
    public static let alikeMargin = 0.05
    public static let askAfterPhotos = 5
    public static let askAgainDays = 30
    /// New faces he asks about in one go.
    public static let askAtOnce = 5
    public static let seriesMin = 3
    /// What a photo must be worth to join a series, and how good it must be if the series has fewer than `seriesMin`.
    public static let seriesBar = 0.3
    public static let seriesFair = 0.2
    public static let seriesWaitDays = 7
    public static let awayKilometres = 50.0
    /// A trip goes on after this long without photos, and longer if the next one is taken near the last.
    public static let tripGapHours = 24
    public static let tripQuietDays = 3
    public static let tripQuietKilometres = 25.0
    public static let eventGapHours = 3
    public static let eventKilometres = 5.0
    public static let eventMinPhotos = 8
    /// Photos within this long count as one moment, and an event has many more of them than usual.
    public static let momentMinutes = 10
    public static let eventMinMoments = 4
    public static let eventTimesUsual = 3.0
    /// A trip or an event is left alone this long after it ends.
    public static let restDays = 7
    public static let cropMinArea = 0.6
    /// For a subject that is very small in the photo.
    public static let cropMinAreaLost = 0.3
    public static let cropMinGain = 0.08
    /// Each of these alone is enough for a copy to be another photo than the original, see `Change`: how far the colours move,
    /// the share of the photo that is cut away, and the degrees it is turned. Set by looking at everyday photos next to their originals.
    public static let copyColour = 3.5
    public static let copyAreaLost = 0.15
    public static let copyDegrees = 2.0
    /// Degrees. Less isn't noticed, more is probably on purpose.
    public static let straightenMin = 0.5
    public static let straightenMax = 8.0
    /// Degrees, by posts and walls. They are read less exactly than a horizon, but are never a slope.
    public static let uprightMin = 1.5
    public static let uprightMax = 10.0
    public static let maxWaiting = 14
    /// At least this long from one find to the next, also when a new day begins.
    public static let darkroomHours = 8
    /// The same when he brings another on the same day.
    public static let soonHours = 4
    /// Shown in one day, at most.
    public static let findsADay = 2
    /// How often he brings another the same day, and how often he skips one. Out of 1.
    public static let moodGood = 0.15
    public static let moodLazy = 0.25
    /// Photos on a roll of film. A full one brings the next find the same day, and this many get him up on a lazy day.
    public static let filmPhotos = 24
    public static let filmWakes = 12
    /// Photos no further apart than this are one burst, and count as one.
    public static let burstSeconds = 2
    public static let expireDays = 30
    public static let undoDays = 30
    public static let returnDays = 365
    public static let quietFromHour = 22
    public static let quietToHour = 8
    /// Decisions before the app asks about anonymous statistics, and about the other settings.
    public static let statisticsAskAfter = 10
    /// Settings he asks about in one day.
    public static let settingsAtOnce = 3
    public static let statisticsDays = 7

    static let all: [String: Double] = [
        "personAlike": personAlike, "animalAlike": animalAlike, "alikeMargin": alikeMargin,
        "askAfterPhotos": Double(askAfterPhotos), "askAgainDays": Double(askAgainDays), "askAtOnce": Double(askAtOnce),
        "seriesMin": Double(seriesMin), "seriesBar": seriesBar, "seriesFair": seriesFair,
        "seriesWaitDays": Double(seriesWaitDays), "awayKilometres": awayKilometres, "tripGapHours": Double(tripGapHours),
        "tripQuietDays": Double(tripQuietDays), "tripQuietKilometres": tripQuietKilometres, "eventGapHours": Double(eventGapHours),
        "eventKilometres": eventKilometres, "eventMinPhotos": Double(eventMinPhotos), "momentMinutes": Double(momentMinutes),
        "eventMinMoments": Double(eventMinMoments), "eventTimesUsual": eventTimesUsual, "restDays": Double(restDays),
        "cropMinArea": cropMinArea,
        "cropMinAreaLost": cropMinAreaLost, "cropMinGain": cropMinGain,
        "copyColour": copyColour, "copyAreaLost": copyAreaLost, "copyDegrees": copyDegrees,
        "straightenMin": straightenMin, "straightenMax": straightenMax,
        "uprightMin": uprightMin, "uprightMax": uprightMax, "maxWaiting": Double(maxWaiting),
        "darkroomHours": Double(darkroomHours), "soonHours": Double(soonHours), "findsADay": Double(findsADay),
        "moodGood": moodGood, "moodLazy": moodLazy, "filmPhotos": Double(filmPhotos), "filmWakes": Double(filmWakes),
        "burstSeconds": Double(burstSeconds), "expireDays": Double(expireDays), "undoDays": Double(undoDays), "returnDays": Double(returnDays),
        "quietFromHour": Double(quietFromHour), "quietToHour": Double(quietToHour),
        "statisticsAskAfter": Double(statisticsAskAfter), "settingsAtOnce": Double(settingsAtOnce), "statisticsDays": Double(statisticsDays),
    ]
}
