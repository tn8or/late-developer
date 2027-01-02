package dk.latedeveloper.app

import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.net.Uri
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import dk.latedeveloper.darkroom.Copy
import dk.latedeveloper.darkroom.Darkroom
import dk.latedeveloper.darkroom.Place
import dk.latedeveloper.darkroom.Setting
import dk.latedeveloper.darkroom.Visit
import dk.latedeveloper.photos.PhoneDarkroom
import dk.latedeveloper.photos.draw
import dk.latedeveloper.photos.toBitmap
import dk.latedeveloper.rules.ErrorReport
import dk.latedeveloper.rules.Freedom
import dk.latedeveloper.rules.Kind
import dk.latedeveloper.rules.Language
import dk.latedeveloper.rules.Recipe
import dk.latedeveloper.rules.Sighting
import dk.latedeveloper.rules.Someone
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.FlowCollector
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.transformLatest
import kotlinx.coroutines.launch
import java.io.File
import java.io.IOException
import kotlin.math.max
import kotlin.math.roundToInt

enum class Access { ALLOWED, NOT_YET, REFUSED }

/** Turns where the user is, and what is in the buffer, into the page to show. Lives as long as the app, so nothing is lost when the phone is turned. */
@OptIn(ExperimentalCoroutinesApi::class)
class PhotoModel(
    private val darkroom: PhoneDarkroom,
    private val scope: CoroutineScope,
    isWorking: StateFlow<Boolean>,
    access: StateFlow<Access>,
    language: StateFlow<Language>,
    /** The page is told again when this changes, because it can say "yesterday". */
    today: StateFlow<Any>,
    /** Has the darkroom look for more to do. */
    private val wake: () -> Unit,
    /** Null if this version of the app can't send errors. */
    private val sendError: (suspend (ErrorReport) -> Boolean)?,
) : Actions {
    private val room = darkroom.room
    private val visit = Visit(room, darkroom.choice) { scope.launch(Dispatchers.Default) { it() } }

    /** Taps are dealt with one at a time and away from the screen's own thread, because some of them draw a photo. */
    private val taps = Dispatchers.Default.limitedParallelism(1)

    /** Only for the photo being looked at. */
    private val pictures = Recent(24)
    /** For the strip below it, which is long for a long trip. */
    private val small = Recent(100)

    private class Recent(private val most: Int) : LinkedHashMap<String, ImageBitmap>(16, 0.75f, true) {
        override fun removeEldestEntry(eldest: Map.Entry<String, ImageBitmap>) = size > most
    }

    /** Null until the first page is ready. */
    val page: StateFlow<Page?> = combine(visit.place, combine(room.shelf.all, room.copies) { _, copies -> copies }, isWorking, access, combine(language, today) { language, _ -> language }) { place, copies, working, access, language ->
        visit.check()
        Now(place, copies, working, access, language)
    }.transformLatest { page(it) }.stateIn(scope, SharingStarted.WhileSubscribed(5_000), null)

    private data class Now(val place: Place, val copies: Map<String, Map<String, Copy>>, val isWorking: Boolean, val access: Access, val language: Language)

    private suspend fun FlowCollector<Page>.page(now: Now) {
        when (val place = now.place) {
            Place.Front -> while (true) {
                if (room.isDrying) room.countFilm()
                val page = front(now)
                emit(page)
                // They clear up while someone looks, and the first one is taken down when its time comes.
                if (page !is Page.Drying) break
                delay(60_000)
            }
            is Place.Look -> look(place, now.copies[place.id].orEmpty())
            is Place.Done -> emit(Page.Done(place.id, place.review))
            Place.Saving -> emit(Page.Saving())
            Place.NotSaved -> emit(Page.Saving(failed = true, hasProblem = room.problems.newest.value != null))
            Place.Kept -> emit(Page.Kept)
            is Place.Binned -> emit(Page.Binned(place.id))
            Place.Fetching -> emit(Page.Fetching)
            Place.Developing -> emit(Page.Developing)
            Place.Unreadable -> emit(Page.Unreadable)
            Place.Bin -> emit(binned(now.language))
            Place.Log -> emit(Page.Log)
            Place.Licences -> emit(Page.Licences)
            is Place.Question -> emit(Page.Question(place.setting, place.number, place.count))
            Place.Statistics -> room.tally.all.collect { emit(Page.Statistics(it)) }
            is Place.Problem -> room.problems.newest.collect { problem -> problem?.let { emit(Page.Problem(it, canSend = sendError != null)) } }
            Place.HowFar -> darkroom.choice.all.collect { emit(Page.HowFar(it)) }
            Place.People -> room.people.all.collect { all ->
                emit(if (!all.isOn) Page.MayHeKnow else Page.People(all.known.sortedWith(compareBy(String.CASE_INSENSITIVE_ORDER) { it.name }).map { known(it) }, all.toAskAbout(room.today).isNotEmpty()))
            }
            is Place.Who -> {
                val all = room.people.all.value
                val faces = room.people.unnamed(place.group)
                val animals = if (faces.firstOrNull()?.kind != Sighting.Kind.ANIMAL) null else
                    Page.Who.Animals(portraits(faces.filter { it.id in place.faces }), place.leftOut, all.likely(place.group).map { Page.Who.Named(it.id, it.name) })
                emit(Page.Who(place.group, portrait(faces), photosIn(faces), all.choices(place.group).isNotEmpty(), animals, place.number, place.count, place.hint))
            }
            is Place.WhichOne -> emit(Page.WhichOne(
                portrait(room.people.unnamed(place.who.group).filter { it.id in place.who.agreed }),
                room.people.all.value.choices(place.who.group).map { known(it) },
            ))
            is Place.Met -> room.people.all.value.known.find { it.id == place.id }?.let { someone ->
                val (new, before) = room.people.faces(someone.id).partition { it.group == place.who.group && (it.kind == Sighting.Kind.PERSON || it.id in place.who.agreed) }
                emit(Page.Met(someone.name, place.isNew, listOfNotNull(portrait(before), portrait(new)), place.who.rest.isNotEmpty()))
            }
            is Place.Someone -> room.people.all.collect { all ->
                val someone = all.known.find { it.id == place.id } ?: return@collect
                // Only some are shown. When one is taken away, the next takes its place.
                emit(Page.Someone(known(someone), portraits(room.people.faces(someone.id).take(MOST_FACES))))
            }
            is Place.Forget -> emit(Page.Forget(room.people.all.value.known.find { it.id == place.id }?.name))
        }
    }

    private suspend fun known(someone: Someone): Known {
        val faces = room.people.faces(someone.id)
        return Known(someone.id, someone.name, photosIn(faces), portrait(faces), someone.isHidden)
    }

    private fun photosIn(faces: List<Sighting>) = faces.distinctBy { it.photo }.size

    private suspend fun portraits(faces: List<Sighting>) = faces.mapNotNull { face -> portrait(listOf(face))?.let { face.id to it } }.toMap()

    /** The first one is the best one. */
    private suspend fun portrait(faces: List<Sighting>): ImageBitmap? = faces.firstOrNull()?.let { portrait(it.id) }

    private suspend fun portrait(face: String): ImageBitmap? = picture("face $face", small) { room.portrait(face)?.toBitmap()?.asImageBitmap() }

    private fun front(now: Now): Page {
        val hasAccess = now.access == Access.ALLOWED
        val inBin = room.binned().size
        // A photo that was shared to the app can be looked at without access to the rest.
        val next = visit.front()?.takeIf { hasAccess || it.kind == Kind.ASKED }
        val words = next?.let { room.words(it, now.language) }
        return when {
            next != null && words != null ->
                Page.Ready(words, some(next.photos.filter { it.recipe != null }).mapNotNull { developed(it.photo, it.recipe!!, 900) }, inBin)
            !hasAccess -> Page.Access(wasRefused = now.access == Access.REFUSED)
            room.isDrying -> Page.Drying(inBin, hanging(), room.mood)
            now.isWorking -> Page.Working(inBin)
            else -> Page.Nothing(inBin, room.hasStarted)
        }
    }

    private fun hanging() = room.line().mapNotNull { one ->
        val first = one.suggestion.photos.firstOrNull { it.recipe != null } ?: return@mapNotNull null
        developed(first.photo, first.recipe!!, 400)?.let { Page.Drying.Hanging(it, one.clarity) }
    }

    private suspend fun FlowCollector<Page>.look(place: Place.Look, copies: Map<String, Copy>) {
        val item = room.shelf[place.id] ?: return
        val key = place.review.current
        val recipe = item.photos.find { it.photo == key }?.recipe ?: return
        val isSeries = item.kind.isSeries
        val look = Page.Look(
            place.review, isSeries, before = null, after = null,
            strip = if (!isSeries) emptyMap() else item.photos.mapNotNull { photo ->
                photo.recipe?.let { developed(photo.photo, it, STRIP_AT) }?.let { photo.photo to it }
            }.toMap(),
            copies = copies,
            named = named(key, place.corrected) { face -> synchronized(small) { small["face $face"] } },
            strangers = strangers(key, place.corrected) { face -> synchronized(small) { small["face $face"] } },
        )
        // The old pictures stay until the new ones are there. Another photo starts empty.
        val shown = page.value as? Page.Look
        if (shown?.review?.current != key) emit(look)
        else emit(look.copy(before = shown.before, after = shown.after))

        val before = picture("before $key") { room.before(place.id, key)?.toBitmap()?.asImageBitmap() }
        val whole = look.copy(before = before, after = developed(key, recipe, 1600))
        emit(whole)
        if (look.named.any { it.picture == null } || look.strangers.any { it.picture == null })
            emit(whole.copy(named = named(key, place.corrected) { portrait(it) }, strangers = strangers(key, place.corrected) { portrait(it) }))
    }

    private inline fun named(photo: String, corrected: Map<String, String>, picture: (String) -> ImageBitmap?) =
        room.people.all.value.named(photo, corrected).map { Page.Look.Named(it.sighting, it.someone.id, it.someone.name, picture(it.sighting), it.isCorrected) }

    private inline fun strangers(photo: String, corrected: Map<String, String>, picture: (String) -> ImageBitmap?) =
        room.people.all.value.strangers(photo, corrected).map { Page.Look.Stranger(it.sighting, it.likely.singleOrNull()?.name, picture(it.sighting)) }

    private suspend fun binned(language: Language) = Page.Bin(room.binned().mapNotNull { item ->
        val key = item.photos.first().photo
        val words = room.words(item, language) ?: return@mapNotNull null
        Page.Bin.Item(item.id, words.title, picture("whole $key") {
            room.original(key)?.let { darkroom.library.picture(it, 320) }?.toBitmap()?.asImageBitmap()
        })
    })

    /** The film on the front page has room for a few, so a long series shows some from all of it. */
    private fun <T> some(photos: List<T>) = if (photos.size <= ON_FRONT) photos else List(ON_FRONT) { photos[it * (photos.size - 1) / (ON_FRONT - 1)] }

    private fun developed(key: String, recipe: Recipe, longest: Int): ImageBitmap? {
        val from = if (longest <= STRIP_AT) small else pictures
        val name = "after $key $longest ${recipe.hashCode()}"
        return synchronized(from) { from[name] ?: load(darkroom.previews.file(key), longest)?.also { from[name] = it } }
    }

    private inline fun picture(name: String, among: Recent = pictures, make: () -> ImageBitmap?): ImageBitmap? =
        synchronized(among) { among[name] } ?: make()?.also { synchronized(among) { among[name] = it } }

    /** One at a time, because each takes a lot of memory. The user sees after first, so that comes first. */
    override fun closeUp(photo: String): Flow<CloseUp> = flow {
        val id = (visit.place.value as? Place.Look)?.id ?: return@flow
        val after = large { room.closeUp(id, photo)?.draw() }
        emit(CloseUp(null, after))
        emit(CloseUp(large { room.before(id, photo, Darkroom.CLOSE_UP_AT)?.toBitmap() }, after))
    }.flowOn(Dispatchers.Default)

    /** Null if the phone has no room for it. Then the picture already on screen has to do. */
    private inline fun large(make: () -> Bitmap?): ImageBitmap? = try {
        // Smaller versions to draw from, so that fine detail doesn't flicker when it isn't zoomed in on.
        make()?.apply { setHasMipMap(true) }?.asImageBitmap()
    } catch (_: OutOfMemoryError) {
        null
    }

    // Taps

    private fun tap(step: suspend (Visit) -> Unit) { scope.launch(taps) { step(visit) } }

    override fun openLog() = tap { it.openLog() }
    override fun openLicences() = tap { it.openLicences() }
    override fun openStatistics() = tap { it.openStatistics() }
    override fun allowStatistics(yes: Boolean) = tap { it.allowStatistics(yes) }
    override fun answer(setting: Setting, yes: Boolean) = tap { it.answer(setting, yes); wake() }
    override fun openProblem() = tap { it.openProblem() }
    /** Not among the taps, which would have to wait for the network. */
    override fun sendProblem(report: ErrorReport) { sendError?.let { scope.launch { room.problems.send(report, it) } } }
    override fun openHowFar() = tap { it.openHowFar() }
    override fun choose(freedom: Freedom) = tap { it.choose(freedom); wake() }
    override fun openPeople() = tap { it.openPeople() }
    override fun meetPeople() = tap { it.meetPeople(); wake() }
    override fun declinePeople() = tap { it.declinePeople() }
    override fun openSomeone(id: String) = tap { it.openSomeone(id) }
    override fun openForget(id: String?) = tap { it.openForget(id) }
    override fun forget() = tap { it.forget(); synchronized(small) { small.clear() } }
    override fun ask() = tap { it.ask() }
    override fun leaveOut(face: String) = tap { it.leaveOut(face) }
    override fun name(name: String) = tap { it.name(name) }
    override fun knowThem() = tap { it.knowThem() }
    override fun join(id: String) = tap { it.join(id) }
    override fun undoMeeting() = tap { it.undoMeeting() }
    override fun goOn() = tap { it.goOn() }
    override fun notNow() = tap { it.notNow() }
    override fun neverAsk() = tap { it.neverAsk() }
    override fun rename(id: String, name: String) = tap { it.rename(id, name) }
    override fun notThem(face: String, id: String) = tap { it.notThem(face, id) }
    override fun correct(face: String, id: String) = tap { it.correct(face, id) }
    override fun askAbout(face: String) = tap { it.askAbout(face) }
    /** Photos can be suggested again, so there may be more to do. */
    override fun hide(id: String, hidden: Boolean) = tap { it.hide(id, hidden); wake() }
    override fun openBin() = tap { it.openBin() }
    override fun look() = tap { it.look() }
    /** Straight to one that was just made. */
    fun look(id: String) = tap { it.look(id) }
    override fun back() = tap { it.back() }
    override fun pick(photo: String) = tap { it.pick(photo) }
    override fun keep() = tap { it.keep() }
    override fun bin() = tap { it.bin() }
    override fun keepRest() = tap { it.keepRest() }
    override fun putBack(id: String) = tap { it.putBack(id) }
    override fun putOneBack() = tap { it.putOneBack() }
    override fun moveOn() = tap { it.moveOn() }

    /** A photo was shared to the app. */
    fun develop(shared: Uri?) = tap { visit -> visit.ask { shared?.let { darkroom.library.hand(it) } } }

    /** The app is in sight. */
    fun arrive() = tap { it.arrive() }

    /** The app is out of sight. */
    fun leave() {
        tap { it.leave() }
        synchronized(pictures) { pictures.clear() }
        synchronized(small) { small.clear() }
    }

    companion object {
        /** The most photos on the film on the front page. */
        private const val ON_FRONT = 10
        /** The longest side of a photo in the strip. */
        private const val STRIP_AT = 200
        private const val MOST_FACES = 30

        /** Null if the file is gone, or can't be read. */
        fun load(file: File, longest: Int): ImageBitmap? = try {
            ImageDecoder.decodeBitmap(ImageDecoder.createSource(file)) { decoder, info, _ ->
                decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                val share = longest.toDouble() / max(info.size.width, info.size.height)
                if (share < 1) decoder.setTargetSize((info.size.width * share).roundToInt().coerceAtLeast(1), (info.size.height * share).roundToInt().coerceAtLeast(1))
            }.asImageBitmap()
        } catch (_: IOException) {
            null
        }
    }
}
