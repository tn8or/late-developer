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

enum class Language { ENGLISH, DANISH }

/**
 * The app's voice: short and a little dry, in British English or Danish. Built from what is known, so it is always true.
 * The Danish is written to sound right in Danish, not to match word for word.
 */
object Caption {
    /**
     * [people] are those the user has named, from [Acquaintances.company]. A missing fact is left out.
     * With [stays] the text is for somewhere it can be read on another day, such as a notification, so it doesn't say "today".
     */
    fun found(
        kind: Kind, taken: Moment, now: Moment, count: Int, place: String? = null, people: List<String> = emptyList(),
        language: Language = Language.ENGLISH, stays: Boolean = false,
    ): String {
        // A series can last for days, so only a single photo is from one of them.
        val time = (if (kind.isSeries || stays) null else day(taken, now, language)) ?: time(taken, now, language)
        val year = taken.date.year
        val number = number(count, language)
        return when (language) {
            Language.ENGLISH -> {
                val company = company(people, "with", "and")
                when (kind) {
                    Kind.SINGLE -> "Found one$company from $time."
                    Kind.TRIP -> "Found that trip" + place?.let { " to $it" }.orEmpty() + "$company from $time."
                    Kind.EVENT -> "Found that day" + place?.let { " in $it" }.orEmpty() + "$company from $time."
                    Kind.EARLIER_YEAR -> "Found this week in $year$company."
                    Kind.ASKED -> "This one was your idea."
                } + if (kind.isSeries) " $number of them." else ""
            }
            Language.DANISH -> {
                val company = company(people, "med", "og")
                when (kind) {
                    Kind.SINGLE -> "Fandt et billede$company fra $time."
                    Kind.TRIP -> "Fandt den der tur" + place?.let { " til $it" }.orEmpty() + "$company fra $time."
                    Kind.EVENT -> "Fandt den der dag" + place?.let { " i $it" }.orEmpty() + "$company fra $time."
                    Kind.EARLIER_YEAR -> "Fandt den her uge i $year$company."
                    Kind.ASKED -> "Det her var din idé."
                } + if (kind.isSeries) " $number ${if (count == 1) "billede" else "billeder"}." else ""
            }
        }
    }

    /** The first three, so the line stays short. */
    private fun company(people: List<String>, with: String, and: String): String {
        val named = people.take(3)
        return when (named.size) {
            0 -> ""
            1 -> " $with ${named[0]}"
            else -> " $with ${named.dropLast(1).joinToString()} $and ${named.last()}"
        }
    }

    fun ready(count: Int, language: Language = Language.ENGLISH): String = number(count, language) + when (language) {
        Language.ENGLISH -> if (count == 1) " photo ready." else " photos ready."
        Language.DANISH -> if (count == 1) " billede klar." else " billeder klar."
    }

    /** In words up to twelve, with a capital letter. */
    fun number(count: Int, language: Language = Language.ENGLISH): String =
        NUMBERS.getValue(language).getOrNull(count - 1) ?: "$count"

    /** Null if it is another day, or if it isn't the same day where the photo was taken as where the user is now. */
    private fun day(taken: Moment, now: Moment, language: Language): String? {
        if (taken.day != Moment(taken.seconds, now.offset).day) return null
        val isDanish = language == Language.DANISH
        return when (now.day - taken.day) {
            0L -> if (isDanish) "i dag" else "today"
            1L -> if (isDanish) "i går" else "yesterday"
            2L -> if (isDanish) "i forgårs" else "the day before yesterday"
            else -> null
        }
    }

    private fun time(taken: Moment, now: Moment, language: Language): String {
        val then = taken.date
        val today = now.date
        val isDanish = language == Language.DANISH
        val month = MONTHS.getValue(language)[then.month - 1]
        return when ((today.year - then.year) * 12 + today.month - then.month) {
            in Int.MIN_VALUE..0 -> if (isDanish) "denne måned" else "this month"
            1 -> if (isDanish) "sidste måned" else "last month"
            in 2..11 -> if (isDanish) "sidste $month" else "last $month"
            else -> "$month ${then.year}"
        }
    }

    private val NUMBERS = mapOf(
        Language.ENGLISH to listOf("One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten", "Eleven", "Twelve"),
        Language.DANISH to listOf("Ét", "To", "Tre", "Fire", "Fem", "Seks", "Syv", "Otte", "Ni", "Ti", "Elleve", "Tolv"),
    )
    private val MONTHS = mapOf(
        Language.ENGLISH to listOf(
            "January", "February", "March", "April", "May", "June",
            "July", "August", "September", "October", "November", "December",
        ),
        Language.DANISH to listOf(
            "januar", "februar", "marts", "april", "maj", "juni",
            "juli", "august", "september", "oktober", "november", "december",
        ),
    )
}
