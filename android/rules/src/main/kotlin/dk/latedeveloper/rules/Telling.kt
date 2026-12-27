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
    /** [people] are those the user has named, from [Acquaintances.company]. A missing fact is left out. */
    fun found(
        kind: Kind, taken: Moment, now: Moment, count: Int, place: String? = null, people: List<String> = emptyList(),
        language: Language = Language.ENGLISH,
    ): String {
        val time = time(taken, now, language)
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

    /** The one thing that changed the photo most. */
    fun done(recipe: Recipe, language: Language = Language.ENGLISH): String {
        val crop = recipe.crop
        val (english, danish) = when {
            recipe.moment != null -> "Found a sharper moment, with fewer pixels." to "Fandt et skarpere øjeblik med færre pixels."
            recipe.touch?.kind == Touch.FISHEYE -> "Gave it a slight bulge." to "Gav det en lille bule."
            recipe.touch?.kind == Touch.LIGHT -> "Put a little light on the subject." to "Satte lidt lys på motivet."
            recipe.touch?.kind == Touch.BOKEH -> "Softened the background." to "Gjorde baggrunden blød."
            recipe.style.saturation == 0.0 -> "Took the colour out." to "Tog farven ud."
            crop != null && crop.angle != 0.0 -> "Straightened it up." to "Rettede det op."
            crop != null -> "Cropped it a little." to "Beskar det lidt."
            recipe.balance.haze >= 0.05 -> "Gave it a little more contrast." to "Gav det lidt mere kontrast."
            recipe.balance.shadows >= 0.2 -> "Lifted the shadows a bit." to "Løftede skyggerne lidt."
            recipe.balance.exposure >= 0.2 -> "Brightened it a touch." to "Gjorde det en anelse lysere."
            recipe.balance.exposure <= -0.2 -> "Toned it down a touch." to "Gjorde det en anelse mørkere."
            recipe.style.saturation * recipe.balance.colour > 1 -> "Brought out the colours a bit." to "Fremhævede farverne lidt."
            recipe.balance.clarity >= 0.4 -> "Gave it a little more contrast." to "Gav det lidt mere kontrast."
            else -> "Calmed the colours a bit." to "Dæmpede farverne lidt."
        }
        return if (language == Language.DANISH) danish else english
    }

    fun ready(count: Int, language: Language = Language.ENGLISH): String = number(count, language) + when (language) {
        Language.ENGLISH -> if (count == 1) " photo ready." else " photos ready."
        Language.DANISH -> if (count == 1) " billede klar." else " billeder klar."
    }

    /** In words up to twelve, with a capital letter. */
    fun number(count: Int, language: Language = Language.ENGLISH): String =
        NUMBERS.getValue(language).getOrNull(count - 1) ?: "$count"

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
