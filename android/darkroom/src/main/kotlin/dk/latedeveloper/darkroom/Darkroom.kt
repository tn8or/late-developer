package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.Balance
import dk.latedeveloper.rules.Box
import dk.latedeveloper.rules.Colour
import dk.latedeveloper.rules.Cropper
import dk.latedeveloper.rules.DAY
import dk.latedeveloper.rules.DarkroomTime
import dk.latedeveloper.rules.Depth
import dk.latedeveloper.rules.Edit
import dk.latedeveloper.rules.Freedom
import dk.latedeveloper.rules.Kind
import dk.latedeveloper.rules.Language
import dk.latedeveloper.rules.Measured
import dk.latedeveloper.rules.Moment
import dk.latedeveloper.rules.Notifier
import dk.latedeveloper.rules.PhotoFacts
import dk.latedeveloper.rules.Picker
import dk.latedeveloper.rules.Picture
import dk.latedeveloper.rules.Proposals
import dk.latedeveloper.rules.Recipe
import dk.latedeveloper.rules.Renderer
import dk.latedeveloper.rules.Report
import dk.latedeveloper.rules.SeededRandom
import dk.latedeveloper.rules.SeriesFinder
import dk.latedeveloper.rules.Shaken
import dk.latedeveloper.rules.Sharper
import dk.latedeveloper.rules.State
import dk.latedeveloper.rules.Style
import dk.latedeveloper.rules.StyleName
import dk.latedeveloper.rules.Suggestion
import dk.latedeveloper.rules.Taste
import dk.latedeveloper.rules.Touch
import dk.latedeveloper.rules.choose
import dk.latedeveloper.rules.lightOfFace
import dk.latedeveloper.rules.of
import dk.latedeveloper.rules.ranks
import dk.latedeveloper.rules.shrunk
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.io.File
import java.io.IOException
import java.util.UUID

/** A photo as the phone's library lists it, before it is opened. */
data class LibraryPhoto(val mediaId: Long, val modified: Long, val size: Long, val addedAt: Long, val isScreenshot: Boolean) {
    /** Shared to the app, which has a private copy of it. The library's own numbers are never below zero. */
    val isHanded: Boolean get() = mediaId < 0
}

/** What a photo's file says about itself, and a small copy of it. */
class Sighting(
    /** Seconds since 1970 on the camera's own clock, if the photo says when it was taken. */
    val takenLocal: Long?,
    val offset: Int,
    val camera: String?,
    val latitude: Double?,
    val longitude: Double?,
    val picture: Picture,
)

interface Library {
    /** Null without access. The app's own copies are not in it. */
    suspend fun photos(): List<LibraryPhoto>?
    /** One of [photos] or [handed], or null if it is gone. */
    suspend fun photo(mediaId: Long): LibraryPhoto?
    /** The private copies of photos that were shared to the app. Needs no access. */
    suspend fun handed(): List<LibraryPhoto>
    /** Deletes one of [handed]. Never anything in the library. */
    suspend fun letGo(mediaId: Long)
    /** Null if it can't be opened. */
    suspend fun look(photo: LibraryPhoto): Sighting?
    /** Turned the right way up, with the longer side at most [longest]. Null if it can't be opened. */
    suspend fun picture(photo: LibraryPhoto, longest: Int): Picture?
    /** Shows [see] the frames from around the time a Motion Photo was taken, one at a time. None if there is no video. */
    suspend fun frames(photo: LibraryPhoto, longest: Int, see: (VideoFrame) -> Unit)
    /** One frame, as large as the video has it. Null if it can't be read. */
    suspend fun frame(photo: LibraryPhoto, seconds: Double): Picture?
}

class VideoFrame(
    /** Into the video. The same number gives the same frame again. */
    val seconds: Double,
    /** Seconds from the photo, below zero before it. */
    val fromPhoto: Double,
    val picture: Picture,
)

interface Eyes {
    fun score(picture: Picture): Double
    fun faces(picture: Picture): List<Box>
    fun things(picture: Picture): List<Thing>
    /** Null if it can't be told. */
    fun depth(picture: Picture): Depth?
}

interface Previews {
    fun has(name: String): Boolean
    fun save(name: String, picture: Picture)
    fun keepOnly(names: Set<String>)
}

interface Album {
    /** Makes the full version from the original. Saving the same [name] twice gives one copy. A blurred background needs [depth]. */
    @Throws(IOException::class)
    suspend fun save(photo: LibraryPhoto, recipe: Recipe, name: String, depth: Depth?)
}

/** A suggestion, and the photo in it that the user asked for. */
class Asked(val item: Suggestion, val photo: String)

/** How a round that a tester asked for ended. */
sealed interface Round {
    data class Found(val id: String) : Round
    data object Nothing : Round
    /** Without access, or something went wrong. */
    data object Stopped : Round
}

/**
 * From photo library to buffer to saved copy, in steps so small that a run can be stopped at any time
 * and the next one carries on.
 */
class Darkroom(
    private val library: Library,
    private val eyes: Eyes,
    private val album: Album,
    private val previews: Previews,
    folder: File,
    private val clock: () -> Moment,
    private val seed: () -> ULong,
    /** How far the user lets the app go. */
    private val freedom: () -> Freedom = { Freedom.CLASSIC },
    /** Who is in the photos, once the user has said yes. On a phone it has to be in a folder that is left out of backups. */
    val people: AddressBook = AddressBook(File(folder, "people")),
    /** Only made once the user has said yes, and closed after each run. */
    private val recogniser: () -> Recogniser = { Recogniser { emptyList() } },
) {
    val shelf = Shelf(File(folder, "buffer"))
    val notes = Notes(File(folder, "notes.json"))
    val tally = Tally(File(folder, "statistics.json"))
    private val looked = LookBook(File(folder, "looked.jsonl"))
    private val saving = Mutex()
    private val running = Mutex()

    private val now get() = clock().seconds
    private val taste get() = Taste(notes.current.taste)

    enum class Step { LOOKED, DEVELOPED }

    /** Works until there is nothing left to do. One run at a time. */
    suspend fun run(onStep: (Step) -> Unit = {}) = running.withLock { work(onStep) }

    // For test builds only, and goes away with the button (LATE-72).
    private val rounds = Mutex()
    @Volatile private var askedRound: CompletableDeferred<Round>? = null
    internal val isRoundWanted get() = askedRound != null

    /** Makes one new suggestion right away, however many are waiting. A run that is going on makes it on the way. */
    suspend fun oneMoreRound(): Round = rounds.withLock {
        val round = CompletableDeferred<Round>()
        askedRound = round
        try {
            coroutineScope {
                val own = launch { running.withLock { if (round.isActive) work(onStep = {}, onlyRound = true) }; round.complete(Round.Stopped) }
                round.await().also { own.cancel() }
            }
        } finally {
            askedRound = null
        }
    }

    /** False if it has to see more photos first. */
    private suspend fun workOnRound(random: SeededRandom, hasSeenAll: Boolean, onStep: (Step) -> Unit): Boolean {
        val round = askedRound?.takeIf { it.isActive } ?: return true
        if (!hasSeenAll && looked.all.size < ENOUGH) return false
        while (true) {
            currentCoroutineContext().ensureActive()
            val next = pickNew() ?: pick(random, hasSeenAll)
            if (next == null) {
                if (hasSeenAll) round.complete(Round.Nothing)
                return hasSeenAll
            }
            shelf.add(next)
            for (photo in next.photos) if (develop(shelf[next.id] ?: break, photo.photo)) onStep(Step.DEVELOPED)
            // Without any photo that could be developed it is gone, and there may be another.
            if (shelf[next.id]?.isReady(now) == true) { round.complete(Round.Found(next.id)); return true }
        }
    }

    private suspend fun work(onStep: (Step) -> Unit, onlyRound: Boolean = false) {
        val photos = library.photos()
        // What was shared to the app needs no access to the library.
        saveKept()
        shelf.all.value.forEach { suggestion -> shelf.change(suggestion.id) { it.expired(now) } }
        letGo()
        if (photos == null) return
        // An empty library is more likely one that can't be seen right now. Nothing is thrown away because of it.
        if (photos.isEmpty()) { askedRound?.complete(Round.Nothing); return }
        tidy(photos)
        val seed = seed()
        mayHaveNew = true
        val since = newSince() ?: Long.MAX_VALUE
        // What is new first, and the rest in a mixed order, so the first ranks say something about the whole library.
        val unseen = ArrayDeque(photos.filter { photo -> looked[photo.mediaId]?.let { it.isCurrent(photo) && it.shaken != null && !shouldSeek(it) } != true }.sortedWith(compareBy({ it.addedAt <= since }, { SeededRandom(seed + it.mediaId.toULong()).nextBits() })))
        val random = SeededRandom(seed)
        while (true) {
            repeat(minOf(BATCH, unseen.size)) {
                currentCoroutineContext().ensureActive()
                looked.add(listOf(lookAt(unseen.removeFirst())))
                onStep(Step.LOOKED)
            }
            currentCoroutineContext().ensureActive()
            if (workOnRound(random, hasSeenAll = unseen.isEmpty(), onStep) && onlyRound) return
            if (onlyRound) continue
            val developed = developNext(random, hasSeenAll = unseen.isEmpty(), hasSeenNew = unseen.none { it.addedAt > since }, onStep)
            if (!developed && unseen.isEmpty()) break
        }
        meet(photos)
    }

    // The people and animals

    /** Finds out who is in the photos, if the user has said yes. */
    private suspend fun meet(photos: List<LibraryPhoto>) {
        if (!people.isOn) return
        people.keepOnly(looked.all.mapTo(HashSet()) { it.key })
        val unmet = photos.mapNotNull { photo ->
            val seen = looked[photo.mediaId]?.takeIf { !it.isBroken && !it.isScreenshot && !it.isOfScreen } ?: return@mapNotNull null
            if (people.hasSeen(seen.key, photo.modified)) null else seen.key to photo
        }.distinctBy { it.first }
        if (unmet.isEmpty()) return
        try {
            recogniser().use { recogniser ->
                for ((key, photo) in unmet) {
                    currentCoroutineContext().ensureActive()
                    // False once the user has changed their mind.
                    if (!people.look(key, photo.modified, recogniser) { library.picture(photo, PREVIEW_AT) }) break
                }
            }
        } finally {
            people.save()
        }
        leaveOutHidden()
    }

    /** Takes what is waiting out of the buffer if someone the user doesn't want to see is in it. What the user asked for stays. */
    private fun leaveOutHidden() {
        val hidden = people.all.value.hiddenPhotos
        if (hidden.isEmpty()) return
        for (item in shelf.all.value) if (item.state == State.WAITING && item.kind != Kind.ASKED) {
            for (photo in item.photos) if (photo.photo in hidden) drop(item.id, photo.photo)
        }
    }

    /** "Don't show me this one." */
    fun hide(id: String, hidden: Boolean) {
        people.change { it.hide(id, hidden) }
        leaveOutHidden()
    }

    /** A square picture of a face or an animal, or null if its photo can't be opened. */
    suspend fun portrait(sighting: String): Picture? {
        val photo = people.all.value.sightings.find { it.id == sighting }?.photo ?: return null
        val box = people.place(sighting) ?: return null
        return library.picture(original(photo) ?: return null, PREVIEW_AT)?.portrait(box)?.shrunk(PORTRAIT_AT)
    }

    /** Local days since 1970. */
    val today: Long get() = clock().day

    /** The buffer's photo in the library, if it is still there. */
    suspend fun original(key: String): LibraryPhoto? {
        return library.photo(looked.withKey(key)?.mediaId ?: return null)
    }

    /** When a photo in the buffer was taken. */
    fun taken(key: String): Moment? = looked.withKey(key)?.moment

    /** Whether it has looked in the library yet. What was shared to the app doesn't count. */
    val hasStarted: Boolean get() = looked.all.any { it.mediaId >= 0 }

    /** What the user meets first, if anything is ready. */
    fun next(): Suggestion? = Front.next(shelf.all.value, clock(), ::takenAt)

    /** This one, if it can still be on the front page. */
    fun still(id: String): Suggestion? = shelf[id]?.takeIf { it.state == State.SHOWN || it.isReady(now) }

    /** Whether the next find is ready, but has to wait for its time. */
    val isDrying: Boolean get() = DarkroomTime.next(shelf.all.value, clock(), ::takenAt)?.let { it.opens > now } == true

    /** What hangs up to dry meanwhile, the next one first. */
    fun line(): List<DarkroomTime.Hanging> = DarkroomTime.line(shelf.all.value, clock(), ::takenAt)

    /** When the first photo was taken, in seconds since 1970. Null if it hasn't been found again after a move. */
    private fun takenAt(item: Suggestion): Long? = item.photos.firstOrNull()?.let { taken(it.photo) }?.seconds

    /** Photos taken after this are new. Null if there is no last time, or one of them is waiting already. */
    private fun newSince(): Long? = DarkroomTime.newSince(shelf.all.value, ::takenAt)

    /** The title and line for a suggestion, with the names of those who are in it. */
    fun words(item: Suggestion, language: Language): Words? = taken(item.photos.first().photo)?.let {
        val names = people.all.value.company(item.photos.map { photo -> photo.photo }).map { someone -> someone.name }
        Front.words(item, it, clock(), language, shelf.all.value, names)
    }

    /** Turned down, and can still be put back. The latest first. */
    fun binned(): List<Suggestion> = shelf.all.value.filter { it.undone(now) != null }.sortedByDescending { it.decidedAt }

    /** The part of the photo that the recipe keeps, as the camera took it. All of it if it was turned, so it can be seen that it leaned. */
    suspend fun before(id: String, key: String, longest: Int = PREVIEW_AT): Picture? {
        val crop = (shelf[id] ?: return null).photos.find { it.photo == key }?.recipe?.crop
        val picture = library.picture(original(key) ?: return null, longest) ?: return null
        if (crop != null && crop.angle != 0.0) return picture
        return Renderer(picture, Recipe(balance = Balance.none, style = UNTOUCHED, crop = crop)).picture()
    }

    /** Draws the developed photo from the original, large enough to zoom in on. Null if the original can't be opened. */
    suspend fun closeUp(id: String, key: String): Renderer? {
        val recipe = (shelf[id] ?: return null).photos.find { it.photo == key }?.recipe ?: return null
        val original = original(key) ?: return null
        return Renderer(picture(original, CLOSE_UP_AT, recipe.moment) ?: return null, recipe, depth(recipe, original))
    }

    /** The photos whose crop the user has undone. */
    fun uncropped(id: String): Set<String> = notes.current.uncropped[id].orEmpty()

    /** Whether it is time to ask about the anonymous statistics. */
    fun shouldAskAboutStatistics(): Boolean = tally.current.shouldAsk(shelf.all.value.count { it.state in DECIDED })

    /** Sends the anonymous statistics if the user said yes and a week has passed. [app] is the app's version. */
    suspend fun sendStatistics(app: String, post: suspend (Report) -> Boolean) = tally.send(app, { now }, post)

    fun show(id: String): Suggestion? = shelf.change(id) { it.shown(now) }

    /** Keeps all, some or none of a suggestion's photos. Follow it with [saveKept]. */
    fun decide(id: String, keep: Set<String>): Suggestion? {
        val shown = shelf[id] ?: return null
        val decided = shelf.change(id) { it.decided(keep, now) } ?: return null
        tally.count(Edit.decided(shown, keep, uncropped(id)), now)
        val kept = decided.state == State.KEPT
        val reason = notes.current.reasons[id]
        val answers = Taste.answers(shown.photos.mapNotNull { photo -> photo.recipe?.let { it.style.name to (photo.photo in keep) } })
        notes.change { noted ->
            val taste = Taste.keys(shown.kind, null, reason).fold(Taste(noted.taste)) { taste, key -> taste.after(key, kept) }
            val all = answers.fold(taste) { learned, (style, isKept) -> Taste.keys(Kind.ASKED, style, null).fold(learned) { it, key -> it.after(key, isKept) } }
            noted.copy(taste = all.weights, reasons = noted.reasons - id, uncropped = noted.uncropped - id)
        }
        return decided
    }

    /** Takes back a rejection and develops the photos again at once. */
    suspend fun putBack(id: String): Suggestion? {
        shelf.change(id) { it.undone(now) } ?: return null
        return showNow(id)
    }

    /**
     * Develops a photo that was shared to the app, at once. [photo] is one of [Library.handed].
     * Null if it can't be read, and then the copy is gone.
     */
    suspend fun ask(photo: LibraryPhoto): Asked? {
        val seen = lookAt(photo)
        if (seen.isBroken) { library.letGo(photo.mediaId); return null }
        val known = known(seen)
        if (known == null) looked.add(listOf(seen)) else library.letGo(photo.mediaId)
        val key = (known ?: seen).key

        val before = shelf.all.value.filter { item -> item.photos.any { it.photo == key } }
        val item = before.firstOrNull { it.state == State.SHOWN } ?: before.firstOrNull { it.state == State.WAITING }
            ?: before.firstOrNull { it.photos.size == 1 && it.undone(now) != null }?.let { binned -> shelf.change(binned.id) { it.undone(now) } }
            ?: Suggestion.new(UUID.randomUUID().toString(), Kind.ASKED, listOf(key), now, notes.current.device).also(shelf::add)
        return showNow(item.id)?.takeIf { shown -> shown.photos.any { it.photo == key } }?.let { Asked(it, key) }
    }

    /** The photo that [seen] is a copy of, if the app knows it and can still open it. Null if there is any doubt. */
    private suspend fun known(seen: LookedAt): LookedAt? {
        val others = looked.all.filter { !it.isBroken && it.mediaId != seen.mediaId }
        val same = others.firstOrNull { it.size == seen.size && it.look == seen.look && it.measured == seen.measured }
            // Sent through another app it can be a different file, but an edited one is a different photo.
            ?: others.filter { it.isSameShot(seen) }.singleOrNull()
        return same?.takeIf { known -> library.photo(known.mediaId)?.let(known::isCurrent) == true }
    }

    /** Develops what is missing, and shows it. */
    private suspend fun showNow(id: String): Suggestion? {
        while (true) {
            val open = shelf[id] ?: return null
            if (open.state != State.WAITING) return open.takeIf { it.state == State.SHOWN }
            val photo = open.photos.firstOrNull { it.recipe == null } ?: return show(id) ?: shelf[id]?.takeIf { it.state == State.SHOWN }
            develop(open, photo.photo, isAskedFor = true)
        }
    }

    /** Undoes the crop of a photo that is being looked at, or puts it back. The rest of the recipe stays. */
    suspend fun crop(id: String, key: String, on: Boolean) {
        val shown = shelf[id]?.takeIf { it.state == State.SHOWN } ?: return
        val old = shown.photos.find { it.photo == key }?.recipe ?: return
        val original = original(key) ?: return
        val moment = looked.withKey(key)?.sharper?.takeIf { it.seconds == old.moment }
        val crop = if (on) recipe(shown, key, original, moment)?.crop else null
        val new = old.copy(crop = crop)
        previews.save(key, Renderer(picture(original, PREVIEW_AT, old.moment) ?: return, new, depth(new, original)).picture())
        shelf.change(id) { it.cropped(key, crop, now) } ?: return
        if (on) forgetUncropped(id, key)
        else if (old.crop != null) notes.change { it.copy(uncropped = it.uncropped + (id to it.uncropped[id].orEmpty() + key)) }
    }

    /** What to notify the user of now, or null. Asking counts as telling. Never with names, because others can see the screen. */
    fun tell(language: Language): Words? {
        // Whoever asked for a photo knows about it.
        val next = Front.next(shelf.all.value.filter { it.kind != Kind.ASKED }, clock(), ::takenAt) ?: return null
        val isNews = next.state == State.WAITING && next.id != notes.current.lastTold
        val time = Notifier.time(clock(), notes.current.lastNotified, isNews)
        if (time == null || time > now) return null
        val taken = taken(next.photos.first().photo) ?: return null
        notes.change { it.copy(lastNotified = now, lastTold = next.id) }
        return Front.words(next, taken, clock(), language, shelf.all.value)
    }

    /** Saves the full version of everything that was kept. What fails is tried again next time. */
    suspend fun saveKept() = saving.withLock {
        for (suggestion in shelf.all.value.filter { it.state == State.KEPT }) {
            var done = true
            for (photo in suggestion.photos.filter { it.kept == true }) {
                currentCoroutineContext().ensureActive()
                val original = original(photo.photo)
                val recipe = photo.recipe
                // An original that is gone is dealt with by tidy, which knows if the library can be read at all.
                if (original == null || recipe == null) { done = false; continue }
                // The very same copy is in the album from when it was shown on its own.
                if (alone(suggestion, photo.photo)?.state == State.SAVED && keptBefore(suggestion, original, photo.photo) == recipe) continue
                val current = if (looked[original.mediaId]?.isCurrent(original) == true) recipe else {
                    looked.add(listOf(lookAt(original)))
                    recipe(suggestion, photo.photo, original, sharper(photo.photo, freedom())) ?: recipe
                }
                try {
                    val depth = depth(current, original)
                    if (depth == null && current.touch?.kind == Touch.BOKEH) throw IOException("The copy would not look like the preview")
                    album.save(original, current, copyName(suggestion.id, photo.photo), depth)
                } catch (_: IOException) {
                    done = false
                }
            }
            if (done) shelf.change(suggestion.id) { it.saved(now) }
        }
    }

    // Before the work starts

    private suspend fun tidy(photos: List<LibraryPhoto>) {
        val there = photos.mapTo(HashSet()) { it.mediaId }
        looked.keepOnly { it in there || it < 0 }
        val stale = notes.current.uncropped.keys.filter { shelf[it]?.state != State.SHOWN }
        if (stale.isNotEmpty()) notes.change { it.copy(uncropped = it.uncropped - stale.toSet()) }

        val byId = photos.associateBy { it.mediaId }
        val open = shelf.all.value.filter { it.state in OPEN }
        // On a new phone the buffer may be older than the look book. Then the photos have to be found again first.
        val isComplete = photos.all { looked[it.mediaId] != null }
        for (suggestion in open) for (photo in suggestion.photos) {
            val known = looked.withKey(photo.photo)
            if (known == null) {
                // What was kept gets time to come back, for instance when the user lets the app see fewer photos for a while.
                val isWaitedFor = suggestion.state == State.KEPT && now - (suggestion.decidedAt ?: now) <= Proposals.UNDO_DAYS * DAY
                if (isComplete && !isWaitedFor) drop(suggestion.id, photo.photo)
                continue
            }
            // A private copy never changes.
            val current = byId[known.mediaId] ?: continue
            if (known.isCurrent(current)) continue
            currentCoroutineContext().ensureActive()
            val again = lookAt(current)
            looked.add(listOf(again))
            val isSamePicture = again.look == known.look && again.measured == known.measured
            if (!isSamePicture && suggestion.state != State.KEPT) redevelop(suggestion.id, photo.photo)
        }
        val wanted = shelf.all.value.filter { it.state == State.WAITING || it.state == State.SHOWN }
            .flatMap { it.photos }.filter { it.recipe != null }.mapTo(HashSet()) { it.photo }
        previews.keepOnly(wanted)
        for (key in wanted) if (!previews.has(key)) shelf.all.value.find { s -> s.state in OPEN && s.photos.any { it.photo == key } }?.let { redevelop(it.id, key) }
    }

    /** Deletes the private copies that nothing can need any more. */
    private suspend fun letGo() {
        val needed = shelf.all.value.filter { it.state in OPEN || it.undone(now) != null }.flatMap { it.photos }.mapTo(HashSet()) { it.photo }
        for (photo in library.handed()) {
            // A new one may be on its way into the buffer.
            if (now - photo.addedAt < HANDED_FOR || looked[photo.mediaId]?.key in needed) continue
            library.letGo(photo.mediaId)
            looked.keepOnly { it != photo.mediaId }
        }
    }

    /** Back to waiting, until the photo is developed again. */
    private fun redevelop(id: String, key: String) {
        forgetUncropped(id, key)
        shelf.change(id) { old ->
            old.copy(state = State.WAITING, shownAt = null, changedAt = now, photos = old.photos.map { if (it.photo == key) it.copy(recipe = null) else it })
        }
    }

    /** The photo has its crop again. */
    private fun forgetUncropped(id: String, key: String) {
        if (key !in uncropped(id)) return
        notes.change { noted ->
            val left = noted.uncropped[id].orEmpty() - key
            noted.copy(uncropped = if (left.isEmpty()) noted.uncropped - id else noted.uncropped + (id to left))
        }
    }

    /** The original is gone, so there is nothing to suggest. */
    private fun drop(id: String, key: String) {
        val left = shelf.change(id) { old -> old.copy(photos = old.photos.filter { it.photo != key }, changedAt = now) }
        if (left?.photos?.isEmpty() == true) shelf.remove(id)
    }

    // Looking

    private suspend fun lookAt(photo: LibraryPhoto): LookedAt {
        val known = looked[photo.mediaId]
        // A photo that was fine before and hasn't changed is not broken, only out of reach right now.
        val sighting = library.look(photo) ?: return known?.takeIf { it.isCurrent(photo) } ?: LookedAt(
            photo.mediaId, photo.modified, photo.size, known?.key ?: "broken-${photo.mediaId}", photo.addedAt, 0,
            score = 0.0, shaken = 0.0, look = "0", measured = List(8) { 0.0 }, isBroken = true,
        )
        val look = Look.of(sighting.picture)
        val takenLocal = sighting.takenLocal
        val fingerprint = if (takenLocal != null) Fingerprint.of(takenLocal, sighting.camera, look) else Fingerprint.withoutTime(photo.addedAt, look)
        val shaken = if (photo.isScreenshot || photo.isHanded) 0.0 else Shaken.chance(sighting.picture)
        val maySeek = freedom().mayRepair
        return LookedAt(
            photo.mediaId, photo.modified, photo.size,
            // A private copy only lives on this phone, so its number will do.
            // The key is kept when the photo is edited, and taken over from the buffer after a move to a new phone.
            key = known?.key ?: if (photo.isHanded) "asked${photo.mediaId}" else Fingerprint.match(fingerprint, lost(fingerprint)) ?: fingerprint,
            taken = if (takenLocal != null) takenLocal - sighting.offset else photo.addedAt, offset = sighting.offset,
            latitude = sighting.latitude, longitude = sighting.longitude,
            score = if (photo.isScreenshot || photo.isHanded) 0.0 else eyes.score(sighting.picture),
            shaken = shaken,
            look = look.toString(16), measured = measure(sighting.picture).values, isScreenshot = photo.isScreenshot, camera = sighting.camera,
            isSought = maySeek, sharper = if (maySeek) seek(photo, sighting.picture, shaken) else null,
        )
    }

    /** A shaken photo from before the user allowed a sharper moment. */
    private fun shouldSeek(seen: LookedAt) = freedom().mayRepair && !seen.isSought && !seen.isBroken && Sharper.isWorthSeeking(seen.shaken ?: 0.0)

    /** Null if the photo is sharp enough, or has no video with anything better. */
    private suspend fun seek(photo: LibraryPhoto, picture: Picture, shaken: Double): SharperMoment? {
        if (!Sharper.isWorthSeeking(shaken)) return null
        val faces = Sharper.Faces.of(eyes.faces(picture.shrunk(SEE_AT)))
        val seconds = mutableListOf<Double>()
        val frames = mutableListOf<Sharper.Frame>()
        library.frames(photo, Shaken.READ_AT) {
            seconds += it.seconds
            frames += Sharper.Frame(it.fromPhoto, Shaken.chance(it.picture), Look.of(it.picture), faces)
        }
        // Looking for faces is slow, so it's only done in the frame that would win.
        while (true) {
            currentCoroutineContext().ensureActive()
            val place = Sharper.choose(Sharper.Frame(0.0, shaken, Look.of(picture), faces), frames) ?: return null
            val best = library.frame(photo, seconds[place])?.shrunk(Shaken.READ_AT) ?: return null
            val found = Sharper.Faces.of(eyes.faces(best.shrunk(SEE_AT)))
            if (found.hasAll(faces)) return SharperMoment(seconds[place], eyes.score(best), frames[place].shaken, measure(best).values)
            frames[place] = frames[place].copy(faces = found)
        }
    }

    /** The moment to use instead of the photo, if the user allows it. */
    private fun sharper(key: String, freedom: Freedom): SharperMoment? = if (freedom.mayRepair) looked.withKey(key)?.sharper else null

    /** The photo itself, or the frame its recipe was made for. */
    private suspend fun picture(photo: LibraryPhoto, longest: Int, moment: Double?): Picture? =
        if (moment == null) library.picture(photo, longest) else library.frame(photo, moment)?.shrunk(longest)

    /** Photos in the buffer that no photo in the library answers to yet. */
    private fun lost(fingerprint: String): List<String> {
        val start = fingerprint.substringBeforeLast("-")
        return shelf.all.value.flatMap { it.photos }.map { it.photo }.filter { it.startsWith(start) && looked.withKey(it) == null }
    }

    private fun measure(picture: Picture): Measured {
        val longest = maxOf(picture.width, picture.height)
        val small = if (longest <= MEASURE_AT) picture
        else picture.resized((picture.width * MEASURE_AT / longest).coerceAtLeast(1), (picture.height * MEASURE_AT / longest).coerceAtLeast(1))
        return Measured.of(small.argb.map { Colour(it shr 16 and 255, it shr 8 and 255, it and 255) })
    }

    // Picking and developing

    /** One photo. False if there is nothing to do. */
    private suspend fun developNext(random: SeededRandom, hasSeenAll: Boolean, hasSeenNew: Boolean, onStep: (Step) -> Unit): Boolean {
        val open = shelf.all.value.filter { it.state == State.WAITING }
        // A photo that hasn't been found again after a move waits until everything has been seen.
        val started = open.firstNotNullOfOrNull { s -> s.photos.find { it.recipe == null && looked.withKey(it.photo) != null }?.let { s to it.photo } }
        if (started != null) {
            if (develop(started.first, started.second)) onStep(Step.DEVELOPED)
            return true
        }
        val hasRoom = if (hasSeenAll) Suggestion.hasRoom(shelf.all.value) else open.size < EARLY && looked.all.size >= ENOUGH
        // The new ones go first, so one of them is made also when enough is waiting.
        val new = if (mayHaveNew && hasSeenNew && (hasSeenAll || looked.all.size >= ENOUGH)) pickNew() else null
        val next = new ?: (if (hasRoom) pick(random, hasSeenAll) else null) ?: return false
        shelf.add(next)
        return true
    }

    /** False once this run has found nothing worth showing among the photos taken since last time. */
    private var mayHaveNew = true

    /** The best photo taken since last time. */
    private fun pickNew(): Suggestion? {
        val since = newSince() ?: return null
        val pick = Picker.new(facts(), since, clock())
        if (pick == null) { mayHaveNew = false; return null }
        return Suggestion.new(UUID.randomUUID().toString(), Kind.SINGLE, listOf(pick.photo), now, notes.current.device).also { made ->
            notes.change { it.copy(reasons = it.reasons + (made.id to pick.reason.key)) }
        }
    }

    private fun pick(random: SeededRandom, hasSeenAll: Boolean): Suggestion? {
        val facts = facts()
        fun new(kind: Kind, photos: List<PhotoFacts>) = Suggestion.new(UUID.randomUUID().toString(), kind, photos.map { it.id }, now, notes.current.device)

        fun series(): Suggestion? {
            // Half a trip is no trip, so this waits until everything has been seen.
            if (!hasSeenAll) return null
            val found = SeriesFinder.find(facts, clock())
            if (found.isEmpty()) return null
            val group = found[random.nextIndex(found.size)]
            SeriesFinder.choose(group.photos)?.let { return new(group.kind, it) }
            // Too few good ones for a series: the best of them on its own. Not if some were shown already, as the rest may be nearly the same.
            return if (group.photos.any { it.isUnavailable }) null else new(Kind.SINGLE, listOf(group.photos.maxBy { it.rank }))
        }

        fun single(): Suggestion? {
            val pick = Picker.single(facts, clock(), taste, random) ?: return null
            return new(Kind.SINGLE, facts.filter { it.id == pick.photo }).also { made ->
                notes.change { it.copy(reasons = it.reasons + (made.id to pick.reason.key)) }
            }
        }
        return if (random.nextDouble() < Picker.seriesShare(taste)) series() ?: single() else single() ?: series()
    }

    private fun facts(): List<PhotoFacts> {
        val freedom = freedom()
        // Only photos with a sharper moment look different on another step.
        val decidedOrOpen = shelf.all.value.filter { item ->
            !item.maySuggestAgain(now, freedom, isClearlyDifferent = item.photos.any { looked.withKey(it.photo)?.sharper != null })
        }
        val hidden = people.all.value.hiddenPhotos
        val taken = decidedOrOpen.flatMap { it.photos }.mapTo(HashSet()) { it.photo }
        val inSeries = decidedOrOpen.filter { it.kind.isSeries }.flatMap { it.photos }.mapTo(HashSet()) { it.photo }
        val notForSeries = decidedOrOpen.filter { !it.mayJoinSeries }.flatMap { it.photos }.mapTo(HashSet()) { it.photo }
        val photos = looked.all.filter { !it.isBroken && !it.isScreenshot && !it.isOfScreen && it.mediaId >= 0 }.distinctBy { it.key }
        if (photos.isEmpty()) return emptyList()
        val better = photos.map { it.sharper?.takeIf { freedom.mayRepair } }
        val ranks = ranks(photos.zip(better) { photo, moment -> moment?.score ?: photo.score }, photos.zip(better) { photo, moment -> moment?.shaken ?: photo.shaken ?: 0.0 })
        return photos.mapIndexed { i, photo ->
            PhotoFacts(
                photo.key, photo.moment, photo.latitude, photo.longitude, ranks[i], photo.look.toULong(16), photo.camera,
                isUnavailable = photo.key in taken || photo.key in hidden, wasInSeries = photo.key in inSeries,
                mayJoinSeries = photo.key in taken && photo.key !in notForSeries && photo.key !in hidden,
            )
        }
    }

    /** False if the photo can't be developed or isn't worth it, and is out of the buffer. */
    private suspend fun develop(suggestion: Suggestion, key: String, isAskedFor: Boolean = false): Boolean {
        val original = original(key)
        if (original != null && !isAskedFor && isOfScreen(original)) {
            looked.withKey(key)?.let { looked.add(listOf(it.copy(isOfScreen = true))) }
            drop(suggestion.id, key)
            return false
        }
        val freedom = freedom()
        val recipe = original?.let { keptBefore(suggestion, it, key) ?: recipe(suggestion, key, it, sharper(key, freedom)) }
        val picture = recipe?.let { picture(original, PREVIEW_AT, it.moment) }
        if (picture == null) {
            looked.withKey(key)?.let { looked.add(listOf(it.copy(isBroken = true))) }
            drop(suggestion.id, key)
            return false
        }
        // The preview first: a recipe in the buffer always has one.
        previews.save(key, Renderer(picture, recipe, depth(recipe, original)).picture())
        currentCoroutineContext().ensureActive()
        return shelf.change(suggestion.id) { it.developed(key, recipe, now, freedom) } != null
    }

    /**
     * The recipe of a photo that was kept on its own before it came along in a series. It looks the same there, so it isn't saved twice.
     * Null if the photo has been edited since.
     */
    private fun keptBefore(series: Suggestion, original: LibraryPhoto, key: String): Recipe? = alone(series, key)
        ?.takeIf { original.modified <= (it.decidedAt ?: 0) && (it.freedom ?: Freedom.CLASSIC.key) == freedom().key }
        ?.photos?.find { it.photo == key }?.recipe

    private fun alone(series: Suggestion, key: String): Suggestion? = if (!series.kind.isSeries) null else shelf.all.value.find { item ->
        !item.kind.isSeries && (item.state == State.KEPT || item.state == State.SAVED) && item.photos.any { it.photo == key && it.kept == true }
    }

    private suspend fun isOfScreen(photo: LibraryPhoto): Boolean =
        !photo.isHanded && library.picture(photo, SEE_AT)?.let { Seeing.isOfScreen(eyes.things(it)) } == true

    /** The same photo and taste give the same recipe. Null if the photo can't be opened. */
    private suspend fun recipe(suggestion: Suggestion, key: String, original: LibraryPhoto, moment: SharperMoment?): Recipe? {
        val known = looked.withKey(key) ?: return null
        val light = moment?.light ?: known.light
        val picture = picture(original, SEE_AT, moment?.seconds) ?: return null
        val faces = eyes.faces(picture)
        val scene = Seeing.scene(picture, faces, Seeing.things(picture, eyes::things))
        val others = suggestion.photos.filter { it.photo != key }
        val style = style(suggestion, key, light, faces.isNotEmpty())
        currentCoroutineContext().ensureActive()
        // One extra in a series is plenty.
        val touch = if (scene.subject == null || others.any { other -> (other.recipe ?: alone(suggestion, other.photo)?.photos?.find { it.photo == other.photo }?.recipe)?.touch != null }) null else Touch.choose(scene, picture, eyes.depth(picture))
        // A bend is made to fit the whole photo.
        val crop = if (touch?.kind == Touch.FISHEYE) null else Cropper.choose(scene, Seeing.turned(picture, scene, eyes::things))
        return Recipe(balance = Balance.of(light, faces.map(picture::lightOfFace), style), style = style, crop = crop, touch = touch, moment = moment?.seconds)
    }

    /** Looked at the same way as when the recipe was made. Null if the recipe doesn't need it. */
    private suspend fun depth(recipe: Recipe, original: LibraryPhoto): Depth? =
        if (recipe.touch?.kind == Touch.BOKEH) picture(original, SEE_AT, recipe.moment)?.let(eyes::depth) else null

    /** The photos in a series are given their styles together. */
    private suspend fun style(suggestion: Suggestion, key: String, light: Measured, hasFaces: Boolean): Style {
        val lights = suggestion.photos.mapNotNull { photo -> if (photo.photo == key) key to light else looked.withKey(photo.photo)?.let { photo.photo to it.light } }
        val anyFaces = hasFaces || lights.any { (other, _) ->
            other != key && original(other)?.let { library.picture(it, SEE_AT) }?.let(eyes::faces)?.isNotEmpty() == true
        }
        if (!suggestion.kind.isSeries) return StyleName.choose(lights.map { it.second }, anyFaces, taste).style
        // One that was kept before has its own.
        val colour = suggestion.photos.filter { it.photo != key && alone(suggestion, it.photo) == null }
            .firstNotNullOfOrNull { photo -> photo.recipe?.let { StyleName.of(it.style.name) }?.takeIf { it != StyleName.MONO } }
        return StyleName.chooseSeries(lights.map { it.second }, anyFaces, taste, colour)[lights.indexOfFirst { it.first == key }].style
    }

    /** The same for the same photo, and different for photos that look alike. */
    private fun copyName(id: String, key: String) = "${id.take(8)}-${UUID.nameUUIDFromBytes(key.toByteArray()).toString().take(8)}"

    companion object {
        /** The longer side in pixels of a preview, and of the copy the models see. */
        const val PREVIEW_AT = 1600
        /** The same for a photo that is zoomed in on. Most phone photos are no larger. */
        const val CLOSE_UP_AT = 4096
        const val PORTRAIT_AT = 480
        const val SEE_AT = 640
        private val UNTOUCHED = Style("none", listOf(0.0, 0.25, 0.5, 0.75, 1.0), saturation = 1.0, warmth = 0.0)
        private const val MEASURE_AT = 128
        private const val BATCH = 25
        /** Photos to look at before the first is picked, and how many may wait until all are looked at. */
        private const val ENOUGH = 50
        private const val EARLY = 3
        /** Seconds that a private copy is left alone after it came in. */
        private const val HANDED_FOR = 3600L
        private val DECIDED = setOf(State.KEPT, State.SAVED, State.REJECTED)
        private val OPEN = setOf(State.WAITING, State.SHOWN, State.KEPT)
    }
}
