package dk.latedeveloper.rules

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlin.math.sqrt

/** One face or one animal in one photo. */
@Serializable
data class Sighting(
    val id: String,
    val photo: String,
    val kind: Kind,
    /** Those that look like the same one. Null when it is too uncertain to say. */
    val group: String? = null,
) {
    @Serializable
    enum class Kind(val key: String) {
        @SerialName("person") PERSON("person"),
        @SerialName("animal") ANIMAL("animal"),
    }
}

/** A person or an animal the user has named. The same one can look like several groups: children grow, and it gets dark. */
@Serializable
data class Someone(
    val id: String,
    val kind: Sighting.Kind,
    val name: String,
    /** Empty for an animal, see [Acquaintances]. */
    val groups: Set<String>,
    /** "Don't show me this one." */
    val isHidden: Boolean = false,
)

/**
 * Everyone the app has seen, and who the user says they are. It stays on the device and is never synced.
 *
 * A name given to one face goes for everyone in the group, also those found later. Animals of the same colour look too
 * much alike for that, so an animal only has a name where the user has said so. Its group is for asking about a few at a time.
 */
@Serializable
data class Acquaintances(
    /** Nothing is looked at, grouped or prepared before the user has said yes. */
    val isOn: Boolean = false,
    val sightings: List<Sighting> = emptyList(),
    val known: List<Someone> = emptyList(),
    /** Per sighting, the ones the user says it isn't. */
    private val wrong: Map<String, Set<String>> = emptyMap(),
    /** Per animal, the one the user says it is. */
    private val told: Map<String, String> = emptyMap(),
    /** Per group, the day it may be asked about again. */
    private val askFrom: Map<String, Long> = emptyMap(),
) {
    /** The user said yes. */
    fun turnOn() = copy(isOn = true)

    /** Every face, group and name is gone at once. */
    fun turnOff() = Acquaintances()

    // What the app sees

    fun add(sighting: Sighting) = if (isOn) copy(sightings = sightings.filter { it.id != sighting.id } + sighting) else this

    fun remove(photo: String): Acquaintances {
        val gone = sightings.filter { it.photo == photo }.map { it.id }.toSet()
        return copy(sightings = sightings.filter { it.id !in gone }, wrong = wrong - gone, told = told - gone)
    }

    /** Groups can get new ids when they are made again. A new group belongs to whoever most of it belonged to before. */
    fun regroup(groups: Map<String, String>, kind: Sighting.Kind): Acquaintances {
        val mine = sightings.filter { it.kind == kind }
        val old = mine.mapNotNull { it.group }.toSet()
        val members = mine.filter { it.id in groups }.groupBy { groups.getValue(it.id) }
        val owners = members.mapValues { (_, all) -> most(all.map { who(it)?.id }) }
        val days = members.mapValues { (_, all) -> most(all.map { askFrom[it.group] }) }
        return copy(
            sightings = sightings.map { if (it.kind == kind) it.copy(group = groups[it.id]) else it },
            known = known.map { someone ->
                if (someone.kind == kind && kind == Sighting.Kind.PERSON) someone.copy(groups = owners.filterValues { it == someone.id }.keys.toSet()) else someone
            },
            askFrom = askFrom - old + days.mapNotNull { (group, day) -> day?.let { group to it } },
        )
    }

    /** The value more than half of them share. */
    private fun <T : Any> most(values: List<T?>): T? =
        values.filterNotNull().groupingBy { it }.eachCount().entries.firstOrNull { it.value * 2 > values.size }?.key

    // What the user says

    /** For animals, [only] are the ones the user agrees to. Without it, all in the group that have no name yet. */
    fun name(group: String, name: String, id: String, only: Set<String>? = null): Acquaintances {
        val kind = sightings.firstOrNull { it.group == group }?.kind ?: return this
        // Their photos may be gone, or someone else's name on them. A name nobody has would be left in the list.
        if (kind == Sighting.Kind.ANIMAL && unnamed(group).none { only == null || it.id in only }) return this
        return copy(known = known + Someone(id, kind, name, emptySet())).join(group, id, only)
    }

    /** "You know them already." [only] as in [name]. */
    fun join(group: String, id: String, only: Set<String>? = null): Acquaintances {
        val someone = known.firstOrNull { it.id == id } ?: return this
        if (sightings.none { it.group == group && it.kind == someone.kind }) return this
        if (someone.kind == Sighting.Kind.PERSON) return leave(group).change(id) { it.copy(groups = it.groups + group) }
        val agreed = unnamed(group).map { it.id }.filter { only == null || it in only }
        // What the user corrected stays corrected, unless it is all that is left to agree to.
        val named = agreed.filterNot { isWrong(it, id) }.ifEmpty { agreed }
        return copy(told = told + named.associateWith { id }, wrong = named.fold(wrong) { rest, sighting -> rest.without(sighting, id) })
    }

    /** Undoes [join], with the same [only]. */
    fun leave(group: String, only: Set<String>? = null) = copy(
        known = known.map { it.copy(groups = it.groups - group) },
        told = told - sightings.filter { it.group == group && (only == null || it.id in only) }.map { it.id }.toSet(),
    )

    fun rename(id: String, name: String) = change(id) { it.copy(name = name) }
    fun hide(id: String, hidden: Boolean) = change(id) { it.copy(isHidden = hidden) }

    private fun change(id: String, change: (Someone) -> Someone) = copy(known = known.map { if (it.id == id) change(it) else it })

    /** "That's not them." An animal can be asked about again, but not with that name. */
    fun notThem(sighting: String, id: String) = copy(
        told = if (told[sighting] == id) told - sighting else told,
        wrong = wrong + (sighting to wrong[sighting].orEmpty() + id),
    )

    /** Undoes [notThem]. */
    fun isThem(sighting: String, id: String): Acquaintances {
        val one = sightings.firstOrNull { it.id == sighting }
        if (one == null || !isWrong(sighting, id)) return this
        val isNamed = one.kind == Sighting.Kind.ANIMAL && known.any { it.id == id }
        return copy(told = if (isNamed) told + (sighting to id) else told, wrong = wrong.without(sighting, id))
    }

    private fun isWrong(sighting: String, id: String) = id in wrong[sighting].orEmpty()
    private fun Map<String, Set<String>>.without(sighting: String, id: String) =
        if (sighting in this) this + (sighting to getValue(sighting) - id) else this

    /** Drops the name. The group can be asked about again, unless [never]. */
    fun forget(id: String, never: Boolean = false): Acquaintances {
        val someone = known.firstOrNull { it.id == id } ?: return this
        val groups = someone.groups + sightings.filter { told[it.id] == id }.mapNotNull { it.group }
        return copy(
            known = known - someone,
            told = told.filterValues { it != id },
            wrong = wrong.mapValues { it.value - id }.filterValues { it.isNotEmpty() },
            askFrom = askFrom - groups + if (never) groups.associateWith { NEVER } else emptyMap(),
        )
    }

    fun notNow(group: String, today: Long) = copy(askFrom = askFrom + (group to today + Proposals.ASK_AGAIN_DAYS))
    fun neverAsk(group: String) = copy(askFrom = askFrom + (group to NEVER))

    // What follows from it

    /** Null when the user hasn't named them, or has said it isn't them. */
    fun who(sighting: String): Someone? {
        return who(sightings.firstOrNull { it.id == sighting } ?: return null)
    }

    fun who(sighting: Sighting): Someone? {
        if (sighting.kind == Sighting.Kind.ANIMAL) return told[sighting.id]?.let { id -> known.firstOrNull { it.id == id } }
        val group = sighting.group ?: return null
        return known.firstOrNull { group in it.groups && !isWrong(sighting.id, it.id) }
    }

    /** The ones in a group that the question "who is this?" is about. */
    fun unnamed(group: String): List<Sighting> = sightings.filter { it.group == group && it.id !in told }

    /** One of those with a name in a photo. [isCorrected] when the user has just said that it isn't them, and can still undo it. */
    data class Named(val sighting: String, val someone: Someone, val isCorrected: Boolean)

    /** Everyone with a name in a photo, people before animals. [corrected] has the one each sighting was just said not to be. */
    fun named(photo: String, corrected: Map<String, String> = emptyMap()): List<Named> = sightings.filter { it.photo == photo }.mapNotNull { sighting ->
        val before = corrected[sighting.id]?.takeIf { isWrong(sighting.id, it) }?.let { id -> known.firstOrNull { it.id == id } }
        (before ?: who(sighting))?.let { Named(sighting.id, it, isCorrected = before != null) }
    }.sortedWith(compareBy({ it.someone.kind }, { it.someone.name }, { it.sighting }))

    /** One of those without a name in a photo. [likely] are the names an animal probably has. */
    data class Stranger(val sighting: String, val group: String, val likely: List<Someone>)

    /**
     * Those in a photo the user can say who are, right there: seen in enough photos, or like an animal with a name.
     * Not those that should never be asked about, and not the ones that were [corrected] just now.
     */
    fun strangers(photo: String, corrected: Map<String, String> = emptyMap()): List<Stranger> {
        val here = sightings.filter { it.photo == photo && it.id !in corrected && who(it) == null }
        if (here.isEmpty()) return emptyList()
        val often = mayAskAbout(0).toSet()
        return here.sortedWith(compareBy({ it.kind }, { it.id })).mapNotNull { sighting ->
            val group = sighting.group?.takeIf { askFrom[it] != NEVER } ?: return@mapNotNull null
            val likely = likely(group).filterNot { isWrong(sighting.id, it.id) }
            if (group in often || likely.isNotEmpty()) Stranger(sighting.id, group, likely) else null
        }
    }

    /** The names an animal probably has: those of others in its group, the most used first. Not one the user has said no to for all that are left. */
    fun likely(group: String): List<Someone> {
        val left = unnamed(group)
        val counts = sightings.filter { it.group == group }.mapNotNull { told[it.id] }.groupingBy { it }.eachCount()
        return known.filter { someone -> someone.id in counts && !(left.isNotEmpty() && left.all { isWrong(it.id, someone.id) }) }
            .sortedWith(compareBy({ -counts.getValue(it.id) }, { it.name }, { it.id })).take(MOST_LIKELY)
    }

    /**
     * The groups nobody has named, once they are seen in enough photos. The one in most photos comes first, and a few are enough.
     * [byItself] the app waits after a "not now", and only asks about an animal when it has a name to suggest.
     * The rest is left until the user looks.
     */
    fun toAskAbout(today: Long, byItself: Boolean = false): List<String> = mayAskAbout(today, byItself).take(Proposals.ASK_AT_ONCE)

    /** All of them, also those there isn't time for today. */
    fun mayAskAbout(today: Long, byItself: Boolean = false): List<String> {
        val named = known.flatMap { it.groups }.toSet()
        return sightings.filter { it.group != null && it.id !in told }.groupBy({ it.group!! }, { it.photo }).mapValues { it.value.toSet().size }
            .filter { (group, photos) -> group !in named && photos >= Proposals.ASK_AFTER_PHOTOS && (askFrom[group] ?: 0) <= (if (byItself) today else NEVER - 1) }
            .filter { (group, _) -> !byItself || sightings.any { it.group == group && it.kind == Sighting.Kind.PERSON } || likely(group).isNotEmpty() }
            .entries.sortedWith(compareBy({ -it.value }, { it.key })).map { it.key }
    }

    // Asking before a find is shown

    /**
     * Those in a find that he hasn't asked about yet. Once is enough, whatever the answer was, so no find waits for good.
     * Nobody until the first one has a name: in the beginning the user just gets the finds.
     */
    fun unasked(photos: Set<String>, today: Long): List<String> {
        if (known.isEmpty()) return emptyList()
        val here = sightings.filter { it.photo in photos && it.id !in told }.mapNotNull { it.group }.toSet()
        return mayAskAbout(today, byItself = true).filter { it in here && it !in askFrom }
    }

    /** Whether he has asked by himself today. Every question he asks starts as a "not now". */
    fun hasAsked(today: Long): Boolean = askFrom.containsValue(today + Proposals.ASK_AGAIN_DAYS)

    /** Whether a find has to wait for another day, because there are more in it than he may still ask about today. */
    fun mustWait(photos: Set<String>, today: Long): Boolean = unasked(photos, today).size > (if (hasAsked(today)) 0 else Proposals.ASK_AT_ONCE)

    /** Who he asks about before he shows the first of these finds. If there is time for more, he goes on with those in the others. */
    fun toAskBefore(finds: List<Set<String>>, today: Long): List<String> =
        if (hasAsked(today)) emptyList() else finds.flatMap { unasked(it, today) }.distinct().take(Proposals.ASK_AT_ONCE)

    /** The ones to choose between after "you know them already". */
    fun choices(group: String): List<Someone> {
        val kind = sightings.firstOrNull { it.group == group }?.kind
        return known.filter { it.kind == kind }.sortedWith(compareBy({ it.name }, { it.id }))
    }

    /** Who a series is "with": named, and in at least half of the photos. The one in most photos comes first, and people before animals. */
    fun company(photos: List<String>): List<Someone> {
        val inThese = photos.toSet()
        val counts = sightings.filter { it.photo in inThese }.mapNotNull { sighting -> who(sighting)?.let { it.id to sighting.photo } }
            .distinct().groupingBy { it.first }.eachCount()
        return known.filter { !it.isHidden && (counts[it.id] ?: 0) > 0 && counts.getValue(it.id) * 2 >= inThese.size }
            .sortedWith(compareBy({ it.kind }, { -counts.getValue(it.id) }, { it.name }, { it.id }))
    }

    /** Photos the app shouldn't suggest, because someone in them is hidden. */
    val hiddenPhotos: Set<String> get() = sightings.filter { who(it)?.isHidden == true }.map { it.photo }.toSet()
}

/** A day nobody will see. */
private const val NEVER = 1_000_000_000L

/** More names than this are quicker to find in the list. */
private const val MOST_LIKELY = 3

/** Finds the group a face or an animal belongs to, from the numbers a model gives for what it looks like. */
object Likeness {
    sealed interface Answer
    data class Group(val id: String) : Answer
    data object New : Answer
    data object Unsure : Answer

    /**
     * [groups] holds earlier ones of the same kind, and [owners] the named one each group belongs to.
     * Unsure when two named ones fit almost equally well. Then the app says nothing.
     */
    fun find(look: FloatArray, kind: Sighting.Kind, groups: Map<String, List<FloatArray>>, owners: Map<String, String>): Answer {
        val limit = if (kind == Sighting.Kind.PERSON) Proposals.PERSON_ALIKE else Proposals.ANIMAL_ALIKE
        val fits = groups.map { it.key to alike(look, it.value) }.filter { it.second >= limit }
            .sortedWith(compareBy({ -it.second }, { it.first }))
        val best = fits.firstOrNull() ?: return New
        val owner = owners[best.first] ?: return Group(best.first)
        val rival = fits.any { (group, alike) -> owners[group].let { it != null && it != owner } && best.second - alike < Proposals.ALIKE_MARGIN }
        return if (rival) Unsure else Group(best.first)
    }

    /** How much it looks like the three in the group that it looks most like, from -1 to 1. */
    internal fun alike(look: FloatArray, group: List<FloatArray>): Double =
        group.map { cosine(look, it) }.sortedDescending().take(3).let { if (it.isEmpty()) -1.0 else it.average() }

    internal fun cosine(a: FloatArray, b: FloatArray): Double {
        var both = 0.0
        var first = 0.0
        var second = 0.0
        for (i in 0 until minOf(a.size, b.size)) {
            both += a[i].toDouble() * b[i]
            first += a[i].toDouble() * a[i]
            second += b[i].toDouble() * b[i]
        }
        return if (first == 0.0 || second == 0.0) 0.0 else both / sqrt(first * second)
    }
}
