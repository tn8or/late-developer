package dk.latedeveloper.rules

/** The starting values from the design. shared-tests/proposals.json must say the same. */
object Proposals {
    /** How alike two have to look to be the same one. The numbers belong to the models. */
    const val PERSON_ALIKE = 0.38
    const val ANIMAL_ALIKE = 0.7
    const val ALIKE_MARGIN = 0.05
    const val ASK_AFTER_PHOTOS = 5
    const val ASK_AGAIN_DAYS = 30
    /** New faces he asks about in one go. */
    const val ASK_AT_ONCE = 5
    const val SERIES_MIN = 3
    /** What a photo must be worth to join a series, and how good it must be if the series has fewer than [SERIES_MIN]. */
    const val SERIES_BAR = 0.3
    const val SERIES_FAIR = 0.2
    const val SERIES_WAIT_DAYS = 7
    const val AWAY_KILOMETRES = 50.0
    /** A trip goes on after this long without photos, and longer if the next one is taken near the last. */
    const val TRIP_GAP_HOURS = 24
    const val TRIP_QUIET_DAYS = 3
    const val TRIP_QUIET_KILOMETRES = 25.0
    const val EVENT_GAP_HOURS = 3
    const val EVENT_KILOMETRES = 5.0
    const val EVENT_MIN_PHOTOS = 8
    /** Photos within this long count as one moment, and an event has many more of them than usual. */
    const val MOMENT_MINUTES = 10
    const val EVENT_MIN_MOMENTS = 4
    const val EVENT_TIMES_USUAL = 3.0
    /** A trip or an event is left alone this long after it ends. */
    const val REST_DAYS = 7
    const val CROP_MIN_AREA = 0.6
    /** For a subject that is very small in the photo. */
    const val CROP_MIN_AREA_LOST = 0.3
    const val CROP_MIN_GAIN = 0.08
    /**
     * Each of these alone is enough for a copy to be another photo than the original, see [Change]: how far the colours move,
     * the share of the photo that is cut away, and the degrees it is turned. Set by looking at everyday photos next to their originals.
     */
    const val COPY_COLOUR = 3.5
    const val COPY_AREA_LOST = 0.15
    const val COPY_DEGREES = 2.0
    /** Degrees. Less isn't noticed, more is probably on purpose. */
    const val STRAIGHTEN_MIN = 0.5
    const val STRAIGHTEN_MAX = 8.0
    /** Degrees, by posts and walls. They are read less exactly than a horizon, but are never a slope. */
    const val UPRIGHT_MIN = 1.5
    const val UPRIGHT_MAX = 10.0
    const val MAX_WAITING = 14
    /** At least this long from one find to the next, also when a new day begins. */
    const val DARKROOM_HOURS = 8
    /** The same when he brings another on the same day. */
    const val SOON_HOURS = 4
    /** Shown in one day, at most. */
    const val FINDS_A_DAY = 2
    /** How often he brings another the same day, and how often he skips one. Out of 1. */
    const val MOOD_GOOD = 0.15
    const val MOOD_LAZY = 0.25
    /** Photos on a roll of film. A full one brings the next find the same day, and this many get him up on a lazy day. */
    const val FILM_PHOTOS = 24
    const val FILM_WAKES = 12
    /** Photos no further apart than this are one burst, and count as one. */
    const val BURST_SECONDS = 2
    const val EXPIRE_DAYS = 30
    const val UNDO_DAYS = 30
    const val RETURN_DAYS = 365
    const val QUIET_FROM_HOUR = 22
    const val QUIET_TO_HOUR = 8
    /** Decisions before the app asks about anonymous statistics. */
    const val STATISTICS_ASK_AFTER = 10
    /** Settings he asks about in one day. */
    const val SETTINGS_AT_ONCE = 3
    const val STATISTICS_DAYS = 7

    val all: Map<String, Double> = mapOf(
        "personAlike" to PERSON_ALIKE, "animalAlike" to ANIMAL_ALIKE, "alikeMargin" to ALIKE_MARGIN,
        "askAfterPhotos" to ASK_AFTER_PHOTOS, "askAgainDays" to ASK_AGAIN_DAYS, "askAtOnce" to ASK_AT_ONCE,
        "seriesMin" to SERIES_MIN, "seriesBar" to SERIES_BAR, "seriesFair" to SERIES_FAIR,
        "seriesWaitDays" to SERIES_WAIT_DAYS, "awayKilometres" to AWAY_KILOMETRES, "tripGapHours" to TRIP_GAP_HOURS,
        "tripQuietDays" to TRIP_QUIET_DAYS, "tripQuietKilometres" to TRIP_QUIET_KILOMETRES, "eventGapHours" to EVENT_GAP_HOURS,
        "eventKilometres" to EVENT_KILOMETRES, "eventMinPhotos" to EVENT_MIN_PHOTOS, "momentMinutes" to MOMENT_MINUTES,
        "eventMinMoments" to EVENT_MIN_MOMENTS, "eventTimesUsual" to EVENT_TIMES_USUAL, "restDays" to REST_DAYS,
        "cropMinArea" to CROP_MIN_AREA, "cropMinAreaLost" to CROP_MIN_AREA_LOST, "cropMinGain" to CROP_MIN_GAIN,
        "copyColour" to COPY_COLOUR, "copyAreaLost" to COPY_AREA_LOST, "copyDegrees" to COPY_DEGREES,
        "straightenMin" to STRAIGHTEN_MIN, "straightenMax" to STRAIGHTEN_MAX,
        "uprightMin" to UPRIGHT_MIN, "uprightMax" to UPRIGHT_MAX, "maxWaiting" to MAX_WAITING,
        "darkroomHours" to DARKROOM_HOURS, "soonHours" to SOON_HOURS, "findsADay" to FINDS_A_DAY,
        "moodGood" to MOOD_GOOD, "moodLazy" to MOOD_LAZY, "filmPhotos" to FILM_PHOTOS, "filmWakes" to FILM_WAKES,
        "burstSeconds" to BURST_SECONDS, "expireDays" to EXPIRE_DAYS, "undoDays" to UNDO_DAYS, "returnDays" to RETURN_DAYS,
        "quietFromHour" to QUIET_FROM_HOUR, "quietToHour" to QUIET_TO_HOUR,
        "statisticsAskAfter" to STATISTICS_ASK_AFTER, "settingsAtOnce" to SETTINGS_AT_ONCE, "statisticsDays" to STATISTICS_DAYS,
    ).mapValues { it.value.toDouble() }
}
