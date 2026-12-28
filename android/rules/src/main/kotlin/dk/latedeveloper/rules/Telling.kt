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

    /**
     * The one thing that changed the photo most. If it was straightened, that is always said too.
     * Each change can be said in several ways, and the next [turn] gives another one. See [turn].
     */
    fun done(recipe: Recipe, language: Language = Language.ENGLISH, turn: Int = 0): String {
        val crop = recipe.crop
        val change = when {
            recipe.moment != null -> Change.MOMENT
            recipe.touch?.kind == Touch.FISHEYE -> Change.BULGE
            recipe.touch?.kind == Touch.LIGHT -> Change.LIGHT
            recipe.touch?.kind == Touch.BOKEH -> Change.SOFT_BACKGROUND
            recipe.style.saturation == 0.0 -> Change.NO_COLOUR
            crop != null && crop.angle != 0.0 -> Change.STRAIGHTENED
            crop != null -> Change.CROPPED
            recipe.balance.haze >= 0.05 -> Change.CONTRAST
            recipe.balance.shadows >= 0.2 -> Change.SHADOWS
            recipe.balance.exposure >= 0.2 -> Change.BRIGHTER
            recipe.balance.exposure <= -0.2 -> Change.DARKER
            recipe.style.saturation * recipe.balance.colour > 1 -> Change.MORE_COLOUR
            recipe.balance.clarity >= 0.4 -> Change.CONTRAST
            else -> Change.LESS_COLOUR
        }
        val changes = if (crop != null && crop.angle != 0.0) setOf(Change.STRAIGHTENED, change) else setOf(change)
        return changes.joinToString(" ") {
            val wordings = if (language == Language.DANISH) it.danish else it.english
            wordings[turn % wordings.size]
        }
    }

    /** How many photos were shown before this one, so two in a row never get the same line, and a photo keeps its line. */
    fun turn(photo: String, suggestion: Suggestion, all: List<Suggestion>): Int {
        val shownAt = suggestion.shownAt
        val earlier = all.filter { other ->
            val otherAt = other.shownAt
            other.id != suggestion.id && otherAt != null &&
                (shownAt == null || otherAt < shownAt || otherAt == shownAt && other.id < suggestion.id)
        }
        val index = suggestion.photos.filter { it.recipe != null }.indexOfFirst { it.photo == photo }.coerceAtLeast(0)
        return index + earlier.sumOf { it.photos.size }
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

/** What was done to a photo, and the ways to say it. Every one of them has to be true each time. */
private enum class Change(val english: List<String>, val danish: List<String>) {
    MOMENT(
        listOf(
            "Found a sharper moment, with fewer pixels.",
            "Swapped in a sharper moment, with fewer pixels.",
            "Took a sharper moment from the video. It has fewer pixels.",
        ),
        listOf(
            "Fandt et skarpere øjeblik med færre pixels.",
            "Byttede til et skarpere øjeblik med færre pixels.",
            "Tog et skarpere øjeblik fra videoen. Det har færre pixels.",
        ),
    ),
    BULGE(
        listOf(
            "Gave it a slight bulge.",
            "Let the middle bulge a little.",
            "Gave it a hint of fisheye.",
        ),
        listOf(
            "Gav det en lille bule.",
            "Lod midten bule lidt ud.",
            "Gav det en snert af fiskeøje.",
        ),
    ),
    LIGHT(
        listOf(
            "Put a little light on the subject.",
            "Gave the subject a bit more light.",
            "Brightened the subject a touch.",
        ),
        listOf(
            "Satte lidt lys på motivet.",
            "Gav motivet lidt mere lys.",
            "Lysnede motivet en smule.",
        ),
    ),
    SOFT_BACKGROUND(
        listOf(
            "Softened the background.",
            "Blurred the background.",
            "Let the background step back a little.",
        ),
        listOf(
            "Gjorde baggrunden blød.",
            "Slørede baggrunden.",
            "Lod baggrunden træde lidt tilbage.",
        ),
    ),
    NO_COLOUR(
        listOf(
            "Took the colour out.",
            "Made it black and white.",
            "Left the colours out.",
        ),
        listOf(
            "Tog farven ud.",
            "Gjorde det sort-hvidt.",
            "Sprang farverne over.",
        ),
    ),
    STRAIGHTENED(
        listOf(
            "Straightened it up.",
            "Got it standing straight.",
            "Got it level.",
            "Turned it into place.",
        ),
        listOf(
            "Rettede det op.",
            "Fik det til at stå lige.",
            "Fik det i vater.",
            "Drejede det på plads.",
        ),
    ),
    CROPPED(
        listOf(
            "Cropped it a little.",
            "Took a little off the edges.",
            "Trimmed it a bit.",
            "Tightened the frame a little.",
        ),
        listOf(
            "Beskar det lidt.",
            "Skar lidt af kanten.",
            "Klippede lidt af det.",
            "Strammede udsnittet lidt.",
        ),
    ),
    CONTRAST(
        listOf(
            "Gave it a little more contrast.",
            "Turned the contrast up a touch.",
            "Raised the contrast slightly.",
            "Moved light and dark a little further apart.",
        ),
        listOf(
            "Gav det lidt mere kontrast.",
            "Skruede lidt op for kontrasten.",
            "Satte kontrasten en anelse op.",
            "Trak lyst og mørkt lidt fra hinanden.",
        ),
    ),
    SHADOWS(
        listOf(
            "Lifted the shadows a bit.",
            "Let a little light into the shadows.",
            "Brightened the shadows a touch.",
            "Gave the shadows a bit more light.",
            "Opened up the shadows slightly.",
        ),
        listOf(
            "Løftede skyggerne lidt.",
            "Lukkede lidt lys ind i skyggerne.",
            "Lysnede skyggerne en smule.",
            "Gav skyggerne lidt mere lys.",
            "Hentede lidt frem af skyggerne.",
        ),
    ),
    BRIGHTER(
        listOf(
            "Brightened it a touch.",
            "Turned the light up a little.",
            "Gave it a bit more light.",
            "Made it slightly lighter.",
        ),
        listOf(
            "Gjorde det en anelse lysere.",
            "Skruede lidt op for lyset.",
            "Gav det lidt mere lys.",
            "Lysnede det en smule.",
        ),
    ),
    DARKER(
        listOf(
            "Toned it down a touch.",
            "Turned the light down a little.",
            "Made it slightly darker.",
        ),
        listOf(
            "Gjorde det en anelse mørkere.",
            "Skruede lidt ned for lyset.",
            "Dæmpede lyset en smule.",
        ),
    ),
    MORE_COLOUR(
        listOf(
            "Brought out the colours a bit.",
            "Turned the colours up a little.",
            "Gave the colours a bit more life.",
            "Gave the colours a small push.",
        ),
        listOf(
            "Fremhævede farverne lidt.",
            "Skruede lidt op for farverne.",
            "Gav farverne lidt mere liv.",
            "Gav farverne et lille skub.",
        ),
    ),
    LESS_COLOUR(
        listOf(
            "Calmed the colours a bit.",
            "Turned the colours down a little.",
            "Made the colours slightly quieter.",
            "Took the colours down a notch.",
        ),
        listOf(
            "Dæmpede farverne lidt.",
            "Skruede lidt ned for farverne.",
            "Gjorde farverne lidt roligere.",
            "Tonede farverne lidt ned.",
        ),
    ),
}
