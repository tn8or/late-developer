package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.State
import dk.latedeveloper.rules.Suggestion
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** Where the user is in the app. */
sealed interface Place {
    data object Front : Place
    /** [uncropped] are the photos whose crop the user has undone. */
    data class Look(val id: String, val review: Review, val uncropped: Set<String> = emptySet()) : Place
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
}

/** What each tap does, one at a time. [check] can be called from anywhere. */
class Visit(private val room: Darkroom) {
    private val now = MutableStateFlow<Place>(Place.Front)
    val place: StateFlow<Place> = now.asStateFlow()

    fun look() {
        val next = room.next() ?: return
        open(room.show(next.id) ?: next)
    }

    /** Opens this one, if the user hasn't gone somewhere else. */
    fun look(id: String) {
        if (now.value == Place.Front) room.show(id)?.let { open(it) }
    }

    private fun open(item: Suggestion, photo: String = item.photos.first().photo) {
        now.value = Place.Look(item.id, Review(item.photos.map { it.photo }, current = photo))
    }

    /** Develops a photo that was shared to the app. [hand] fetches the private copy, or gives null if it can't be read. */
    suspend fun ask(hand: suspend () -> LibraryPhoto?) {
        // A series that was gone through counts.
        moveOn()
        now.value = Place.Developing
        val asked = hand()?.let { room.ask(it) }
        // The user may have moved on in the meantime. Then it waits on the front.
        if (now.value != Place.Developing) return
        if (asked == null) now.value = Place.Unreadable else open(asked.item, asked.photo)
    }

    fun openBin() { now.value = Place.Bin }
    fun openLog() { now.value = Place.Log }
    fun openLicences() { now.value = Place.Licences }

    /** To the front, or from the licences to the log they were opened from. False if already at the front, so the phone's own back leaves the app. */
    suspend fun back(): Boolean {
        if (now.value == Place.Front) return false
        if (now.value == Place.Licences) { openLog(); return true }
        moveOn()
        return true
    }

    fun pick(photo: String) = review { it.look(photo) }
    suspend fun keep() = answer(true)
    suspend fun bin() = answer(false)
    fun keepRest() = review { it.keepRest() }

    fun putOneBack() {
        val done = now.value as? Place.Done ?: return
        now.value = Place.Look(done.id, done.review.putOneBack())
    }

    private fun review(step: (Review) -> Review) {
        val at = now.value as? Place.Look ?: return
        val next = step(at.review)
        now.value = if (next.isDone) Place.Done(at.id, next) else at.copy(review = next)
    }

    private suspend fun answer(keep: Boolean) {
        val at = now.value as? Place.Look ?: return
        val item = room.shelf[at.id]
        if (item != null && item.kind.isSeries) return review { if (keep) it.keep() else it.bin() }
        if (room.decide(at.id, if (keep) at.review.photos.toSet() else emptySet()) == null) { now.value = Place.Front; return }
        if (!keep) { now.value = Place.Binned(at.id); return }
        now.value = Place.Saving
        room.saveKept()
        // The user may have moved on in the meantime.
        if (now.value == Place.Saving) now.value = if (room.shelf[at.id]?.state == State.SAVED) Place.Kept else Place.NotSaved
    }

    suspend fun toggleCrop() {
        val at = now.value as? Place.Look ?: return
        val photo = at.review.current
        val isBack = photo in at.uncropped
        room.crop(at.id, photo, on = isBack)
        val still = now.value as? Place.Look ?: return
        if (still.id == at.id) now.value = still.copy(uncropped = if (isBack) still.uncropped - photo else still.uncropped + photo)
    }

    suspend fun putBack(id: String) {
        now.value = Place.Fetching
        val item = room.putBack(id)
        if (now.value != Place.Fetching) return
        if (item == null) now.value = Place.Front else open(item)
    }

    suspend fun moveOn() {
        val done = now.value as? Place.Done
        now.value = Place.Front
        if (done == null) return
        room.decide(done.id, done.review.kept)
        room.saveKept()
    }

    /** The app is out of sight. A series that was gone through counts. */
    suspend fun leave() {
        if (now.value is Place.Done) moveOn()
    }

    /** Back to the front if what is being looked at is no longer there. */
    fun check() {
        val at = now.value
        val id = when (at) { is Place.Look -> at.id; is Place.Done -> at.id; else -> return }
        // Only if the user hasn't gone somewhere else at this very moment.
        if (room.shelf[id]?.state != State.SHOWN) now.compareAndSet(at, Place.Front)
    }
}
