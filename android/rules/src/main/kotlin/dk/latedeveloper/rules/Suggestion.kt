package dk.latedeveloper.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

@Serializable
enum class Kind(val key: String) {
    @SerialName("single") SINGLE("single"),
    @SerialName("trip") TRIP("trip"),
    @SerialName("event") EVENT("event"),
    @SerialName("earlierYear") EARLIER_YEAR("earlierYear"),
    /** One photo that the user picked and asked to have developed now. */
    @SerialName("asked") ASKED("asked");

    val isSeries: Boolean get() = this != SINGLE && this != ASKED

    companion object {
        fun of(key: String): Kind? = entries.firstOrNull { it.key == key }
    }
}

@Serializable
enum class State(val key: String) {
    @SerialName("waiting") WAITING("waiting"),
    @SerialName("shown") SHOWN("shown"),
    /** The user said yes, and the full copy isn't saved yet. */
    @SerialName("kept") KEPT("kept"),
    @SerialName("saved") SAVED("saved"),
    @SerialName("rejected") REJECTED("rejected"),
    @SerialName("expired") EXPIRED("expired");

    companion object {
        fun of(key: String): State? = entries.firstOrNull { it.key == key }
    }
}

@Serializable
data class SuggestedPhoto(
    /** An identity that will hold across devices: Apple's cloud identifier, or the app's fingerprint on Android. */
    val photo: String,
    /** Null until it is developed, and again once it is turned down. */
    val recipe: Recipe? = null,
    val kept: Boolean? = null,
)

/**
 * One photo or one series in the buffer. Times are seconds since 1970.
 * Each step gives a new suggestion, or null if it isn't allowed now.
 * [changedAt] and [device] are for sync, which comes later. Names of people are never stored here.
 */
@Serializable
data class Suggestion(
    val id: String,
    val version: Int,
    val kind: Kind,
    val state: State,
    val photos: List<SuggestedPhoto>,
    val createdAt: Long,
    val shownAt: Long? = null,
    val decidedAt: Long? = null,
    val changedAt: Long,
    val device: String,
    /** How far the app went, if it was further than classic developing. A string, so a step from a newer version survives. */
    val freedom: String? = null,
) {
    fun developed(photo: String, recipe: Recipe, now: Long, freedom: Freedom = Freedom.CLASSIC): Suggestion? {
        if (state != State.WAITING || photos.none { it.photo == photo }) return null
        return copy(
            photos = photos.map { if (it.photo == photo) it.copy(recipe = recipe) else it },
            freedom = freedom.key.takeIf { freedom != Freedom.CLASSIC }, changedAt = now,
        )
    }

    /** All developed, or a series that has waited long enough and has at least three. */
    fun isReady(now: Long): Boolean {
        val done = photos.count { it.recipe != null }
        val waitedLong = now - createdAt >= Proposals.SERIES_WAIT_DAYS * DAY
        return state == State.WAITING && done > 0 && (done == photos.size || waitedLong && done >= Proposals.SERIES_MIN)
    }

    /** Photos that aren't developed by now are dropped from the series. */
    fun shown(now: Long): Suggestion? {
        if (!isReady(now)) return null
        return copy(state = State.SHOWN, photos = photos.filter { it.recipe != null }, shownAt = now, changedAt = now)
    }

    /** Undoes the crop of a photo that is being looked at, or puts it back. The rest of the recipe stays, and there is no extra time to answer. */
    fun cropped(photo: String, crop: Crop?, now: Long): Suggestion? {
        if (state != State.SHOWN || photos.none { it.photo == photo && it.recipe != null }) return null
        return copy(photos = photos.map { if (it.photo == photo) it.copy(recipe = it.recipe?.copy(crop = crop)) else it }, changedAt = now)
    }

    /** Notes which photos of a series are kept so far, so their copies can be made before the rest has an answer. */
    fun keeping(keep: Set<String>, now: Long): Suggestion? {
        if (state != State.SHOWN) return null
        return copy(photos = photos.map { it.copy(kept = if (it.photo in keep) true else null) }, changedAt = now)
    }

    /** Keeps all, some or none of the photos. What isn't kept is stored as a decision only. */
    fun decided(keep: Set<String>, now: Long): Suggestion? {
        if (state != State.SHOWN) return null
        val decided = photos.map { if (it.photo in keep) it.copy(kept = true) else SuggestedPhoto(it.photo, kept = false) }
        return copy(
            state = if (decided.any { it.kept == true }) State.KEPT else State.REJECTED,
            photos = decided, decidedAt = now, changedAt = now,
        )
    }

    fun saved(now: Long): Suggestion? = if (state == State.KEPT) copy(state = State.SAVED, changedAt = now) else null

    /** Takes back a rejection. The photos are then developed again. */
    fun undone(now: Long): Suggestion? {
        if (state != State.REJECTED || now - (decidedAt ?: 0) > Proposals.UNDO_DAYS * DAY) return null
        return copy(state = State.WAITING, photos = photos.map { SuggestedPhoto(it.photo) }, shownAt = null, decidedAt = null, changedAt = now)
    }

    /** Nobody answered. In a series the photos that were kept stay kept, and the rest are let go. */
    fun expired(now: Long): Suggestion? {
        if (state != State.SHOWN || now - (shownAt ?: now) < Proposals.EXPIRE_DAYS * DAY) return null
        val keep = photos.filter { it.kept == true }.map { it.photo }.toSet()
        if (keep.isNotEmpty()) return decided(keep, now)
        return copy(state = State.EXPIRED, photos = photos.map { SuggestedPhoto(it.photo) }, decidedAt = now, changedAt = now)
    }

    /**
     * A year after nobody answered, or when the user has changed how far the app may go.
     * [isClearlyDifferent] is whether the photo would look clearly different there: nobody wants to turn down the same picture twice.
     * It comes back as a new suggestion, so a copy that is already saved is left alone.
     */
    fun maySuggestAgain(now: Long, freedom: Freedom = Freedom.CLASSIC, isClearlyDifferent: Boolean = false): Boolean {
        if (state == State.EXPIRED && now - (decidedAt ?: now) >= Proposals.RETURN_DAYS * DAY) return true
        val isOver = state == State.SAVED || state == State.REJECTED || state == State.EXPIRED
        return isOver && isClearlyDifferent && freedom.key != (this.freedom ?: Freedom.CLASSIC.key)
    }

    /**
     * Whether a trip or an event may have the photo too. Otherwise a trip would lose the best photo of each day that was shown on its own.
     * Not if it was turned down, or is still waiting for an answer.
     */
    val mayJoinSeries: Boolean get() = !kind.isSeries && (state == State.KEPT || state == State.SAVED || state == State.EXPIRED)

    companion object {
        fun new(id: String, kind: Kind, photos: List<String>, now: Long, device: String) = Suggestion(
            id, RecipeJson.VERSION, kind, State.WAITING, photos.map { SuggestedPhoto(it) }, createdAt = now, changedAt = now, device = device,
        )

        /** What the user asked for takes no room from what the app finds. */
        fun hasRoom(suggestions: List<Suggestion>): Boolean =
            suggestions.count { it.state == State.WAITING && it.kind != Kind.ASKED } < Proposals.MAX_WAITING
    }
}
