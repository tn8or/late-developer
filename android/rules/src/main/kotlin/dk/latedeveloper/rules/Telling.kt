package dk.latedeveloper.rules

object Notifier {
    /** When to notify, in seconds since 1970: now or later, or null when there is nothing to show. */
    fun time(now: Moment, lastNotified: Long?, hasSomethingReady: Boolean): Long? {
        if (!hasSomethingReady) return null
        val hour = now.secondOfDay / HOUR
        val toldToday = lastNotified != null && Moment(lastNotified, now.offset).day >= now.day
        val midnight = now.seconds - now.secondOfDay
        return when {
            toldToday || hour >= Proposals.QUIET_FROM_HOUR -> midnight + DAY + Proposals.QUIET_TO_HOUR * HOUR
            hour < Proposals.QUIET_TO_HOUR -> midnight + Proposals.QUIET_TO_HOUR * HOUR
            else -> now.seconds
        }
    }
}

/** The app's voice: British English, short, a little dry. Built from what is known, so it is always true. */
object Caption {
    /** [person] only when the user has named them. A missing fact is left out. */
    fun found(kind: Kind, taken: Moment, now: Moment, count: Int, place: String? = null, person: String? = null): String {
        val company = person?.let { " with $it" }.orEmpty()
        val time = time(taken, now)
        val start = when (kind) {
            Kind.SINGLE -> "Found one$company from $time."
            Kind.TRIP -> "Found that trip" + place?.let { " to $it" }.orEmpty() + "$company from $time."
            Kind.EVENT -> "Found that day" + place?.let { " in $it" }.orEmpty() + "$company from $time."
            Kind.EARLIER_YEAR -> "Found this week in ${taken.date.year}$company."
            Kind.ASKED -> "This one was your idea."
        }
        return if (!kind.isSeries) start else "$start ${number(count)} of them."
    }

    /** The one thing that changed the photo most. */
    fun done(recipe: Recipe): String {
        val crop = recipe.crop
        return when {
            recipe.touch?.kind == Touch.FISHEYE -> "Gave it a slight bulge."
            recipe.touch?.kind == Touch.LIGHT -> "Put a little light on the subject."
            recipe.touch?.kind == Touch.BOKEH -> "Softened the background."
            recipe.style.saturation == 0.0 -> "Took the colour out."
            crop != null && crop.angle != 0.0 -> "Levelled the horizon."
            crop != null -> "Cropped it a little."
            recipe.balance.haze >= 0.05 -> "Gave it a little more contrast."
            recipe.balance.shadows >= 0.2 -> "Lifted the shadows a bit."
            recipe.balance.exposure >= 0.2 -> "Brightened it a touch."
            recipe.balance.exposure <= -0.2 -> "Toned it down a touch."
            recipe.style.saturation * recipe.balance.colour > 1 -> "Brought out the colours a bit."
            recipe.balance.clarity >= 0.4 -> "Gave it a little more contrast."
            else -> "Calmed the colours a bit."
        }
    }

    fun ready(count: Int): String = "${number(count)} ${if (count == 1) "photo" else "photos"} ready."

    private fun time(taken: Moment, now: Moment): String {
        val then = taken.date
        val today = now.date
        val month = MONTHS[then.month - 1]
        return when ((today.year - then.year) * 12 + today.month - then.month) {
            in Int.MIN_VALUE..0 -> "this month"
            1 -> "last month"
            in 2..11 -> "last $month"
            else -> "$month ${then.year}"
        }
    }

    private fun number(count: Int): String = NUMBERS.getOrNull(count - 1) ?: "$count"

    private val NUMBERS = listOf("One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten", "Eleven", "Twelve")
    private val MONTHS = listOf(
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December",
    )
}
