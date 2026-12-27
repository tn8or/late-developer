package dk.latedeveloper.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlin.math.abs

/**
 * What the anonymous statistics say about one photo: rough values, so nothing in them points to a particular photo.
 * The privacy policy has to list every field, so change the policy before adding one.
 */
@Serializable
data class Edit(
    val style: String,
    val light: Light,
    val colour: Colour,
    val crop: Crop,
    val series: Boolean,
    val kept: Boolean,
    /** How many photos with the same answers. */
    val count: Int = 1,
) {
    @Serializable
    enum class Light(val key: String) {
        @SerialName("darker") DARKER("darker"),
        @SerialName("little") LITTLE("little"),
        @SerialName("some") SOME("some"),
        @SerialName("much") MUCH("much");

        companion object {
            fun of(balance: Balance): Light = when {
                balance.exposure <= -0.2 -> DARKER
                balance.exposure >= 0.65 || balance.shadows >= 1.0 -> MUCH
                balance.exposure >= 0.3 || balance.shadows >= 0.4 -> SOME
                else -> LITTLE
            }
        }
    }

    @Serializable
    enum class Colour(val key: String) {
        @SerialName("little") LITTLE("little"),
        @SerialName("some") SOME("some"),
        @SerialName("much") MUCH("much");

        companion object {
            /** How much of a colour cast was removed or how much the colours were brought out, whichever is more. */
            fun of(balance: Balance): Colour {
                val cast = maxOf(abs(balance.red - 1), abs(balance.blue - 1))
                return if (cast >= 0.05 || balance.colour >= 1.2) MUCH else if (cast >= 0.02 || balance.colour >= 1.08) SOME else LITTLE
            }
        }
    }

    @Serializable
    enum class Crop(val key: String) {
        @SerialName("none") NONE("none"),
        @SerialName("little") LITTLE("little"),
        @SerialName("much") MUCH("much"),
        @SerialName("undone") UNDONE("undone");

        companion object {
            fun of(crop: dk.latedeveloper.rules.Crop?, isUndone: Boolean): Crop = when {
                isUndone -> UNDONE
                crop == null -> NONE
                crop.width * crop.height >= 0.8 -> LITTLE
                else -> MUCH
            }
        }
    }

    companion object {
        /**
         * What a decision on [shown] counts as, one for each photo. [uncropped] are those whose crop the user has undone.
         * Photos that the user picked say nothing about the app's own choices, so they don't count.
         */
        fun decided(shown: Suggestion, keep: Set<String>, uncropped: Set<String>): List<Edit> {
            if (shown.state != State.SHOWN || shown.kind == Kind.ASKED) return emptyList()
            return shown.photos.mapNotNull { photo ->
                val recipe = photo.recipe ?: return@mapNotNull null
                val style = StyleName.of(recipe.style.name) ?: return@mapNotNull null
                Edit(
                    style.key, Light.of(recipe.balance), Colour.of(recipe.balance), Crop.of(recipe.crop, photo.photo in uncropped),
                    series = shown.kind.isSeries, kept = photo.photo in keep,
                )
            }
        }
    }
}

/**
 * The anonymous statistics: off until the user says yes, and then counted here until they are sent.
 * Each step gives new statistics for the app to store. Store and send them with [RecipeJson.json].
 */
@Serializable
data class Statistics(
    /** Null until the user has answered. */
    val choice: Boolean? = null,
    /** When the first of the waiting ones was counted, in seconds since 1970. Never sent. */
    val since: Long? = null,
    val edits: List<Edit> = emptyList(),
) {
    /** Whether to ask now. A no is never asked about again. */
    fun shouldAsk(decisions: Int): Boolean = choice == null && decisions >= Proposals.STATISTICS_ASK_AFTER

    /** A no deletes what hasn't been sent. */
    fun choosing(yes: Boolean): Statistics = if (yes) copy(choice = true) else Statistics(choice = false)

    /** Does nothing unless the user has said yes. */
    fun counting(new: List<Edit>, now: Long): Statistics {
        if (choice != true || new.isEmpty()) return this
        val counted = (edits + new).groupBy { it.copy(count = 0) }.values.map { same -> same[0].copy(count = same.sumOf { it.count }) }
        return copy(since = since ?: now, edits = counted)
    }

    fun isDue(now: Long): Boolean = choice == true && since != null && now - since >= Proposals.STATISTICS_DAYS * DAY

    /** Takes out what was sent. What has been counted in the meantime waits for the next report. */
    fun sent(report: Report, now: Long): Statistics {
        val left = edits.map { waiting ->
            waiting.copy(count = waiting.count - (report.edits.find { it.copy(count = waiting.count) == waiting }?.count ?: 0))
        }.filter { it.count > 0 }
        return copy(since = if (left.isEmpty()) null else now, edits = left)
    }
}

/** Exactly what is sent, and all of it. */
@Serializable
data class Report(
    val version: Int = 1,
    val platform: String = "android",
    /** The app's version, such as "1.2". */
    val app: String,
    val edits: List<Edit>,
)
