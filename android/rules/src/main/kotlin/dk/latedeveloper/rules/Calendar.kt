package dk.latedeveloper.rules

import kotlin.math.abs

const val HOUR = 3_600L
const val DAY = 86_400L

data class CivilDate(val year: Int, val month: Int, val day: Int)

/** A point in time and the local offset from UTC there, both in seconds. */
data class Moment(val seconds: Long, val offset: Int = 0) {
    /** Local days since 1 January 1970. */
    val day: Long get() = Math.floorDiv(seconds + offset, DAY)
    val secondOfDay: Long get() = Math.floorMod(seconds + offset, DAY)
    val date: CivilDate get() = dateOf(day)
}

// Howard Hinnant's calendar algorithms: whole numbers only, so both platforms agree on every day.

fun dateOf(day: Long): CivilDate {
    val z = day + 719_468
    val era = Math.floorDiv(z, 146_097L)
    val dayOfEra = z - era * 146_097
    val yearOfEra = (dayOfEra - dayOfEra / 1_460 + dayOfEra / 36_524 - dayOfEra / 146_096) / 365
    val dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100)
    val shifted = (5 * dayOfYear + 2) / 153
    val month = if (shifted < 10) shifted + 3 else shifted - 9
    val year = yearOfEra + era * 400 + if (month <= 2) 1 else 0
    return CivilDate(year.toInt(), month.toInt(), (dayOfYear - (153 * shifted + 2) / 5 + 1).toInt())
}

/** 29 February in an ordinary year gives 1 March. */
fun dayOf(date: CivilDate): Long {
    val year = (if (date.month <= 2) date.year - 1 else date.year).toLong()
    val era = Math.floorDiv(year, 400L)
    val yearOfEra = year - era * 400
    val shifted = if (date.month > 2) date.month - 3 else date.month + 9
    val dayOfYear = (153 * shifted + 2) / 5 + date.day - 1
    return era * 146_097 + yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear - 719_468
}

/** The day of [today]'s anniversary that [moment] is within three days of, or null. This year doesn't count. */
internal fun anniversary(moment: Moment, today: Moment): Long? {
    val day = moment.day
    val date = today.date
    val year = moment.date.year
    return (year - 1..year + 1).filter { it < date.year }
        .map { dayOf(date.copy(year = it)) }
        .firstOrNull { abs(day - it) <= 3 }
}

fun isSameWeekEarlier(moment: Moment, today: Moment): Boolean = anniversary(moment, today) != null
