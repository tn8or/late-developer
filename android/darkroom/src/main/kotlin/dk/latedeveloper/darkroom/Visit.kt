package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.Acquaintances
import dk.latedeveloper.rules.Freedom
import dk.latedeveloper.rules.Kind
import dk.latedeveloper.rules.Proposals
import dk.latedeveloper.rules.State
import dk.latedeveloper.rules.Suggestion
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.UUID

/** Where the user is in the app. */
sealed interface Place {
    data object Front : Place
    /** [corrected] are those the user has just said no to in these photos, and who they were. */
    data class Look(val id: String, val review: Review, val corrected: Map<String, String> = emptyMap()) : Place
    /** The end of a series, which isn't decided on until the user moves on. */
    data class Done(val id: String, val review: Review) : Place
    data object Saving : Place
    /** Kept, but the copy has to wait for the next run. */
    data object NotSaved : Place
    data object Kept : Place
    data class Binned(val id: String) : Place
    /** Something from the bin is being developed again. */
    data object Fetching : Place
    /** A photo that was shared to the app is being developed. */
    data object Developing : Place
    /** What was shared to the app can't be read as a photo. */
    data object Unreadable : Place
    data object Bin : Place
    data object Log : Place
    data object Licences : Place
    /** A setting the user hasn't decided on. Asked once, never on top of a photo. After it he asks about the [rest]. */
    data class Question(val setting: Setting, val rest: List<Setting> = emptyList(), val number: Int = 1) : Place {
        val count get() = number + rest.size
    }
    /** Where the statistics are turned on and off. */
    data object Statistics : Place
    /** The newest error, before the user sends it. [from] is the page it was opened from. */
    data class Problem(val from: Place) : Place
    /** Where the user chooses how far the app may go with a photo. */
    data object HowFar : Place

    /** The people and animals he knows, or whether he may get to know them. */
    data object People : Place
    /**
     * "Who is this?" [isOnTheWay] when he asks by himself, and not because the user went to the list. The answer only
     * goes for the [faces] that are shown, without those that the user has [leftOut]. For a person it goes for the whole group.
     * After it he asks about the groups in [rest]. [number] is which one of them all this is.
     * [before] is the find that comes right after the questions, and [inIt] the groups in it.
     * [from] is the photo the user tapped someone in, and comes back to.
     */
    data class Who(
        val group: String, val isOnTheWay: Boolean, val faces: List<String>, val leftOut: Set<String> = emptySet(),
        val rest: List<String> = emptyList(), val number: Int = 1, val before: String? = null, val inIt: Set<String> = emptySet(),
        val from: Look? = null,
    ) : Place {
        /** What he says about the photo they are in: that there is one, that there are several in it, or that it comes now. */
        enum class Hint { ONE, SEVERAL, LAST }
        val hint: Hint? get() = when {
            before == null -> null
            number == 1 && inIt.size > 1 -> Hint.SEVERAL
            rest.isEmpty() && group in inIt -> Hint.LAST
            else -> Hint.ONE
        }
        val agreed get() = faces.toSet() - leftOut
        val count get() = number + rest.size
    }
    /** "You know them already." */
    data class WhichOne(val who: Who) : Place
    /** Named just now, and it can be undone. */
    data class Met(val who: Who, val id: String, val isNew: Boolean) : Place
    data class Someone(val id: String) : Place
    /** Before a name is deleted. Without [id] it is everyone, and he stops looking. */
    data class Forget(val id: String?) : Place
}

/** What each tap does, one at a time. [check] can be called from anywhere. */
class Visit(
    private val room: Darkroom,
    private val choice: Choice,
    /** Saves what was kept in a series without holding up the next tap. */
    private val meanwhile: suspend (suspend () -> Unit) -> Unit = { it() },
) {
    private val now = MutableStateFlow<Place>(Place.Front)
    val place: StateFlow<Place> = now.asStateFlow()

    @Volatile private var onFront: String? = null
    @Volatile private var isAway = false

    /** The find on the front page. It stays until it is answered or the user leaves the app, also if one with newer photos gets ready. */
    fun front(): Suggestion? = onFront?.let(room::still) ?: room.next().also { onFront = if (isAway) null else it?.id }

    fun look() {
        val next = front() ?: return
        if (!askBefore(next)) open(room.show(next.id) ?: next)
    }

    /** Opens this one, if the user hasn't gone somewhere else. */
    fun look(id: String) {
        if (now.value != Place.Front) return
        if (room.shelf[id]?.let(::askBefore) != true) room.show(id)?.let { open(it) }
    }

    /** Asks who is in a new find before it is shown. False if there is nobody to ask about. */
    private fun askBefore(item: Suggestion): Boolean {
        if (item.state != State.WAITING || item.kind == Kind.ASKED) return false
        val groups = room.toAskBefore(item)
        val inIt = people.all.value.unasked(item.photos.map { it.photo }.toSet(), room.today).toSet() intersect groups.toSet()
        val who = question(groups, isOnTheWay = true)?.copy(before = item.id, inIt = inIt) ?: return false
        now.value = who
        askedOn = room.today
        hasAsked(who)
        return true
    }

    /** What was kept in a series the last time stays kept, and it goes on with the first one without an answer. */
    private fun open(item: Suggestion, photo: String? = null) {
        val photos = item.photos.map { it.photo }
        val kept = item.photos.filter { it.kept == true }.associate { it.photo to true }
        val review = Review(photos, kept, current = photo ?: photos.firstOrNull { it !in kept } ?: photos.first())
        now.value = if (review.isDone) Place.Done(item.id, review) else Place.Look(item.id, review)
    }

    /** Develops a photo that was shared to the app. [hand] fetches the private copy, or gives null if it can't be read. */
    suspend fun ask(hand: suspend () -> LibraryPhoto?) {
        // A series that was gone through counts.
        finish()
        now.value = Place.Developing
        val asked = hand()?.let { room.ask(it) }
        // The user may have moved on in the meantime. Then it waits on the front.
        if (now.value != Place.Developing) return
        if (asked == null) now.value = Place.Unreadable else open(asked.item, asked.photo)
    }

    fun openBin() { now.value = Place.Bin }
    fun openLog() { now.value = Place.Log }
    fun openLicences() { now.value = Place.Licences }
    fun openStatistics() { now.value = Place.Statistics }
    fun openProblem() { now.value.let { if (it == Place.Log || it == Place.NotSaved) now.compareAndSet(it, Place.Problem(it)) } }
    fun openHowFar() { now.value = Place.HowFar }

    /** Whether the app may send anonymous statistics. Can be changed at any time. */
    fun allowStatistics(yes: Boolean) = room.tally.choose(yes)

    /** How far he may go. Also counts as a decision when it is what it was. */
    fun choose(freedom: Freedom) {
        choice.choose(freedom)
        room.decisions.settle(Setting.MOMENT)
    }

    // The settings he asks about

    private fun isDecided(setting: Setting) = room.decisions.isSettled(setting) || when (setting) {
        Setting.PEOPLE -> people.isOn
        Setting.MOMENT -> choice.current != Freedom.CLASSIC
        Setting.STATISTICS -> !room.shouldAskAboutStatistics()
    }

    private fun settingsToAsk(): List<Setting> =
        if (room.decisions.askedOn == room.today || !room.mayAskAboutSettings()) emptyList()
        else Setting.entries.filterNot(::isDecided).take(Proposals.SETTINGS_AT_ONCE)

    /** Does nothing if he is no longer asking about [setting]. */
    fun answer(setting: Setting, yes: Boolean) {
        val at = now.value as? Place.Question ?: return
        if (at.setting != setting) return
        when (setting) {
            Setting.PEOPLE -> if (yes) meetPeople() else room.decisions.settle(setting)
            Setting.MOMENT -> choose(if (yes) Freedom.STEADY else Freedom.CLASSIC)
            Setting.STATISTICS -> allowStatistics(yes)
        }
        now.compareAndSet(at, at.rest.firstOrNull()?.let { Place.Question(it, at.rest.drop(1), at.number + 1) } ?: Place.Front)
    }

    /** To the front, or to the log from the pages that are opened there. False if already at the front, so the phone's own back leaves the app. */
    suspend fun back(): Boolean {
        if (now.value == Place.Front) return false
        if (now.value == Place.Licences || now.value == Place.Statistics || now.value == Place.HowFar) { openLog(); return true }
        when (val at = now.value) {
            Place.People -> openLog()
            is Place.Someone, is Place.Forget -> openPeople()
            is Place.WhichOne -> now.value = at.who
            is Place.Problem -> now.value = at.from
            is Place.Who -> leave(at)
            is Place.Met -> leave(at.who)
            else -> return backToTheFront()
        }
        return true
    }

    private suspend fun backToTheFront(): Boolean {
        // Closing the question is a no.
        (now.value as? Place.Question)?.let { answer(it.setting, false); return true }
        moveOn()
        return true
    }

    fun pick(photo: String) = review { it.look(photo) }
    suspend fun keep() = answer(true)
    suspend fun bin() = answer(false)
    suspend fun keepRest() = answer { it.keepRest() }

    fun putOneBack() {
        val done = now.value as? Place.Done ?: return
        now.value = Place.Look(done.id, done.review.putOneBack())
    }

    private fun review(step: (Review) -> Review) {
        val at = now.value as? Place.Look ?: return
        val next = step(at.review)
        now.value = if (next.isDone) Place.Done(at.id, next) else at.copy(review = next)
    }

    /** In a series each photo is saved as soon as it is kept. If it is binned after that, its copy goes again. */
    private suspend fun answer(step: (Review) -> Review) {
        val id = (now.value as? Place.Look)?.id ?: return
        review(step)
        val review = when (val at = now.value) { is Place.Look -> at.review; is Place.Done -> at.review; else -> return }
        if (room.keep(id, review.kept) != null) meanwhile { room.saveKept() }
    }

    private suspend fun answer(keep: Boolean) {
        val at = now.value as? Place.Look ?: return
        val item = room.shelf[at.id]
        if (item != null && item.kind.isSeries) return answer { if (keep) it.keep() else it.bin() }
        if (room.decide(at.id, if (keep) at.review.photos.toSet() else emptySet()) == null) { now.value = Place.Front; return }
        if (!keep) { now.value = Place.Binned(at.id); return }
        now.value = Place.Saving
        room.saveKept()
        // The user may have moved on in the meantime.
        if (now.value == Place.Saving) now.value = if (room.shelf[at.id]?.state == State.SAVED) Place.Kept else Place.NotSaved
    }

    suspend fun putBack(id: String) {
        now.value = Place.Fetching
        val item = room.putBack(id)
        if (now.value != Place.Fetching) return
        if (item == null) now.value = Place.Front else open(item)
    }

    suspend fun moveOn() {
        val from = now.value
        finish()
        val hasDecided = from is Place.Done || from is Place.Binned || from == Place.Kept || from == Place.NotSaved
        if (!hasDecided) return
        val settings = settingsToAsk()
        if (settings.isNotEmpty()) {
            if (now.compareAndSet(Place.Front, Place.Question(settings.first(), settings.drop(1)))) room.decisions.hasAsked(room.today)
            return
        }
        // Never more than a few in one day, and only about those he hasn't asked about before.
        if (askedOn == room.today || people.all.value.hasAsked(room.today)) return
        val groups = room.toAskBefore(null) + people.all.value.toAskAbout(room.today, byItself = true)
        val who = question(groups.distinct().take(Proposals.ASK_AT_ONCE), isOnTheWay = true) ?: return
        if (now.compareAndSet(Place.Front, who)) { askedOn = room.today; hasAsked(who) }
    }

    // The people and animals

    private var askedOn: Long? = null
    private val people get() = room.people

    private fun question(groups: List<String>, isOnTheWay: Boolean, number: Int = 1): Place.Who? = groups.firstOrNull()?.let { group ->
        Place.Who(group, isOnTheWay, people.unnamed(group).take(MOST_ASKED).map { it.id }, rest = groups.drop(1), number = number)
    }

    fun openPeople() { now.value = Place.People }
    fun openSomeone(id: String) { now.value = Place.Someone(id) }
    fun openForget(id: String?) { now.value = Place.Forget(id) }

    /** The yes that everything about people and animals waits for. */
    fun meetPeople() = people.turnOn()

    /** A no on the page about it, so he doesn't ask later. */
    fun declinePeople() {
        room.decisions.settle(Setting.PEOPLE)
        openLog()
    }

    /** From the list. A few at a time, those in most photos first. */
    fun ask() { question(people.all.value.toAskAbout(room.today), isOnTheWay = false)?.let { now.value = it } }

    /** On to the next one he asks about. */
    fun goOn() { (now.value as? Place.Met)?.let { goOn(it.who) } }

    private fun goOn(who: Place.Who) {
        // The others may have got a name or lost their photos in the meantime.
        val left = people.all.value.mayAskAbout(room.today, byItself = who.isOnTheWay)
        val next = question(who.rest.filter { it in left }, who.isOnTheWay, who.number + 1)?.copy(before = who.before, inIt = who.inIt)
        if (next == null) return leave(who)
        now.value = next
        hasAsked(next)
    }

    /** Without an answer it is a "not now", or he would come back with the same one tomorrow. */
    private fun hasAsked(who: Place.Who) { if (who.isOnTheWay) people.change { it.notNow(who.group, room.today) } }

    /** "That one isn't the same", or it is after all. There is always one left to ask about. */
    fun leaveOut(face: String) {
        val who = now.value as? Place.Who ?: return
        val next = who.copy(leftOut = if (face in who.leftOut) who.leftOut - face else who.leftOut + face)
        if (next.agreed.isNotEmpty()) now.value = next
    }

    fun name(name: String) {
        val who = now.value as? Place.Who ?: return
        if (name.isBlank()) return
        val id = UUID.randomUUID().toString()
        people.change { it.name(who.group, name.trim(), id, who.agreed) }
        met(who, id, isNew = true)
    }

    fun knowThem() { (now.value as? Place.Who)?.let { now.value = Place.WhichOne(it) } }

    /** One of those he knows, from the likely ones or from the list. */
    fun join(id: String) {
        val who = now.value.let { it as? Place.Who ?: (it as? Place.WhichOne)?.who } ?: return
        people.change { it.join(who.group, id, who.agreed) }
        met(who, id, isNew = false)
    }

    private fun met(who: Place.Who, id: String, isNew: Boolean) {
        // The last photo of them may just have been deleted.
        val isDone = people.all.value.let { all -> who.agreed.any { all.who(it)?.id == id } }
        if (isDone) now.value = Place.Met(who, id, isNew) else goOn(who)
    }

    fun undoMeeting() {
        val at = now.value as? Place.Met ?: return
        people.change { if (at.isNew) it.forget(at.id) else it.leave(at.who.group, at.who.agreed) }
        now.value = at.who
    }

    fun notNow() = turnDown { group -> notNow(group, room.today) }
    fun neverAsk() = turnDown { group -> neverAsk(group) }

    private fun turnDown(step: Acquaintances.(String) -> Acquaintances) {
        val who = now.value as? Place.Who ?: return
        people.change { it.step(who.group) }
        goOn(who)
    }

    private fun leave(who: Place.Who) {
        now.value = who.from ?: if (who.isOnTheWay) Place.Front else Place.People
        if (who.before == null) return
        // Closing the questions goes for them all, and then the photo comes anyway.
        people.change { all -> who.rest.fold(all) { rest, group -> rest.notNow(group, room.today) } }
        room.show(who.before)?.let { open(it) }
    }

    fun rename(id: String, name: String) { if (name.isNotBlank()) people.change { it.rename(id, name.trim()) } }
    fun notThem(sighting: String, id: String) = people.change { it.notThem(sighting, id) }

    /** "That isn't Ida" on the photo being looked at, or it is after all. It can be undone until the user moves on. */
    fun correct(sighting: String, id: String) {
        val at = now.value as? Place.Look ?: return
        val isUndone = at.corrected[sighting] == id
        people.change { if (isUndone) it.isThem(sighting, id) else it.notThem(sighting, id) }
        now.compareAndSet(at, at.copy(corrected = if (isUndone) at.corrected - sighting else at.corrected + (sighting to id)))
    }

    /** The user wants to say who someone in the photo being looked at is. Afterwards they are back at the photo. */
    fun askAbout(sighting: String) {
        val at = now.value as? Place.Look ?: return
        val one = people.all.value.strangers(at.review.current, at.corrected).find { it.sighting == sighting } ?: return
        val who = question(listOf(one.group), isOnTheWay = true) ?: return
        // Others that look like an animal with a name may not be the same one, so then it is only about this one.
        val others = if (one.likely.isEmpty()) who.faces - sighting else emptyList()
        now.compareAndSet(at, who.copy(faces = (listOf(sighting) + others).take(MOST_ASKED), from = at))
    }

    fun hide(id: String, hidden: Boolean) = room.hide(id, hidden)

    /** Deletes one name, or everything and stops looking. He doesn't ask again right away about the one the user just let go of. */
    fun forget() {
        val at = now.value as? Place.Forget ?: return
        if (at.id == null) {
            people.turnOff()
            room.decisions.settle(Setting.PEOPLE)
        } else people.change { all ->
            val groups = people.faces(at.id).mapNotNull { it.group }.toSet()
            groups.fold(all.forget(at.id)) { rest, group -> rest.notNow(group, room.today) }
        }
        openPeople()
    }

    /** To the front. */
    private suspend fun finish() {
        val done = now.value as? Place.Done
        now.value = Place.Front
        if (done == null) return
        room.decide(done.id, done.review.kept)
        meanwhile { room.saveKept() }
    }

    private companion object {
        /** More than this are hard to look through. */
        const val MOST_ASKED = 12
    }

    /** The app is in sight. */
    fun arrive() { isAway = false; room.isVisited = true }

    /** The app is out of sight. A series that was gone through counts. The next visit may begin with another find. */
    suspend fun leave() {
        isAway = true
        room.isVisited = false
        onFront = null
        if (now.value is Place.Done) finish()
    }

    /** Back to the front if what is being looked at is no longer there. */
    fun check() {
        val at = now.value
        val id = when (at) { is Place.Look -> at.id; is Place.Done -> at.id; else -> return }
        // Only if the user hasn't gone somewhere else at this very moment.
        if (room.shelf[id]?.state != State.SHOWN) now.compareAndSet(at, Place.Front)
    }
}
