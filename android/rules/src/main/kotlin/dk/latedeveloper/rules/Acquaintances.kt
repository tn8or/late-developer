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
    val groups: Set<String>,
    /** "Don't show me this one." */
    val isHidden: Boolean = false,
)

/** Everyone the app has seen, and who the user says they are. It stays on the device and is never synced. */
@Serializable
data class Acquaintances(
    /** Nothing is looked at, grouped or prepared before the user has said yes. */
    val isOn: Boolean = false,
    val sightings: List<Sighting> = emptyList(),
    val known: List<Someone> = emptyList(),
    /** Per sighting, the ones the user says it isn't. */
    private val wrong: Map<String, Set<String>> = emptyMap(),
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
        return copy(sightings = sightings.filter { it.id !in gone }, wrong = wrong - gone)
    }

    /** Groups can get new ids when they are made again. A new group belongs to whoever most of it belonged to before. */
    fun regroup(groups: Map<String, String>, kind: Sighting.Kind): Acquaintances {
        val mine = sightings.filter { it.kind == kind }
        val old = mine.mapNotNull { it.group }.toSet()
        val members = mine.filter { it.id in groups }.groupBy { groups.getValue(it.id) }
        val owners = members.mapValues { (_, all) -> most(all.map { who(it.id)?.id }) }
        val days = members.mapValues { (_, all) -> most(all.map { askFrom[it.group] }) }
        return copy(
            sightings = sightings.map { if (it.kind == kind) it.copy(group = groups[it.id]) else it },
            known = known.map { someone ->
                if (someone.kind == kind) someone.copy(groups = owners.filterValues { it == someone.id }.keys.toSet()) else someone
            },
            askFrom = askFrom - old + days.mapNotNull { (group, day) -> day?.let { group to it } },
        )
    }

    /** The value more than half of them share. */
    private fun <T : Any> most(values: List<T?>): T? =
        values.filterNotNull().groupingBy { it }.eachCount().entries.firstOrNull { it.value * 2 > values.size }?.key

    // What the user says

    fun name(group: String, name: String, id: String): Acquaintances {
        val kind = sightings.firstOrNull { it.group == group }?.kind ?: return this
        return leave(group).let { it.copy(known = it.known + Someone(id, kind, name, setOf(group))) }
    }

    /** "You know them already." */
    fun join(group: String, id: String): Acquaintances {
        val someone = known.firstOrNull { it.id == id } ?: return this
        if (sightings.none { it.group == group && it.kind == someone.kind }) return this
        return leave(group).change(id) { it.copy(groups = it.groups + group) }
    }

    /** Undoes [join]. */
    fun leave(group: String) = copy(known = known.map { it.copy(groups = it.groups - group) })

    fun rename(id: String, name: String) = change(id) { it.copy(name = name) }
    fun hide(id: String, hidden: Boolean) = change(id) { it.copy(isHidden = hidden) }

    private fun change(id: String, change: (Someone) -> Someone) = copy(known = known.map { if (it.id == id) change(it) else it })

    /** "That's not them." */
    fun notThem(sighting: String, id: String) = copy(wrong = wrong + (sighting to wrong[sighting].orEmpty() + id))

    /** Drops the name. The group can be asked about again, unless [never]. */
    fun forget(id: String, never: Boolean = false): Acquaintances {
        val someone = known.firstOrNull { it.id == id } ?: return this
        return copy(
            known = known - someone,
            wrong = wrong.mapValues { it.value - id }.filterValues { it.isNotEmpty() },
            askFrom = askFrom - someone.groups + if (never) someone.groups.associateWith { NEVER } else emptyMap(),
        )
    }

    fun notNow(group: String, today: Long) = copy(askFrom = askFrom + (group to today + Proposals.ASK_AGAIN_DAYS))
    fun neverAsk(group: String) = copy(askFrom = askFrom + (group to NEVER))

    // What follows from it

    /** Null when the user hasn't named them, or has said it isn't them. */
    fun who(sighting: String): Someone? {
        val group = sightings.firstOrNull { it.id == sighting }?.group ?: return null
        return known.firstOrNull { group in it.groups && it.id !in wrong[sighting].orEmpty() }
    }

    /** The largest group nobody has named, once it is seen in enough photos. */
    fun toAskAbout(today: Long): String? {
        val named = known.flatMap { it.groups }.toSet()
        return sightings.filter { it.group != null }.groupBy({ it.group!! }, { it.photo }).mapValues { it.value.toSet().size }
            .filter { (group, photos) -> group !in named && photos >= Proposals.ASK_AFTER_PHOTOS && (askFrom[group] ?: today) <= today }
            .entries.minWithOrNull(compareBy({ -it.value }, { it.key }))?.key
    }

    /** The ones to choose between after "you know them already". */
    fun choices(group: String): List<Someone> {
        val kind = sightings.firstOrNull { it.group == group }?.kind
        return known.filter { it.kind == kind }.sortedWith(compareBy({ it.name }, { it.id }))
    }

    /** Who a series is "with": named, and in at least half of the photos. The one in most photos comes first, and people before animals. */
    fun company(photos: List<String>): List<Someone> {
        val inThese = photos.toSet()
        val counts = sightings.filter { it.photo in inThese }.mapNotNull { sighting -> who(sighting.id)?.let { it.id to sighting.photo } }
            .distinct().groupingBy { it.first }.eachCount()
        return known.filter { !it.isHidden && (counts[it.id] ?: 0) > 0 && counts.getValue(it.id) * 2 >= inThese.size }
            .sortedWith(compareBy({ it.kind }, { -counts.getValue(it.id) }, { it.name }, { it.id }))
    }

    /** Photos the app shouldn't suggest, because someone in them is hidden. */
    val hiddenPhotos: Set<String> get() = sightings.filter { who(it.id)?.isHidden == true }.map { it.photo }.toSet()
}

/** A day nobody will see. */
private const val NEVER = 1_000_000_000L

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
