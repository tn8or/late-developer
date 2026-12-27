package dk.latedeveloper.app

import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.net.Uri
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import dk.latedeveloper.darkroom.Darkroom
import dk.latedeveloper.darkroom.Place
import dk.latedeveloper.darkroom.Visit
import dk.latedeveloper.photos.PhoneDarkroom
import dk.latedeveloper.photos.draw
import dk.latedeveloper.photos.toBitmap
import dk.latedeveloper.rules.Caption
import dk.latedeveloper.rules.Freedom
import dk.latedeveloper.rules.Kind
import dk.latedeveloper.rules.Language
import dk.latedeveloper.rules.Recipe
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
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
    /** Has the darkroom look for more to do. */
    private val wake: () -> Unit,
) : Actions {
    private val room = darkroom.room
    private val visit = Visit(room)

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
    val page: StateFlow<Page?> = combine(visit.place, room.shelf.all, isWorking, access, language) { place, _, working, access, language ->
        visit.check()
        Now(place, working, access, language)
    }.transformLatest { page(it) }.stateIn(scope, SharingStarted.WhileSubscribed(5_000), null)

    private data class Now(val place: Place, val isWorking: Boolean, val access: Access, val language: Language)

    private suspend fun FlowCollector<Page>.page(now: Now) {
        when (val place = now.place) {
            Place.Front -> emit(front(now))
            is Place.Look -> look(place, now.language)
            is Place.Done -> emit(Page.Done(place.id, place.review))
            Place.Saving -> emit(Page.Saving())
            Place.NotSaved -> emit(Page.Saving(failed = true))
            Place.Kept -> emit(Page.Kept)
            is Place.Binned -> emit(Page.Binned(place.id))
            Place.Fetching -> emit(Page.Fetching)
            Place.Developing -> emit(Page.Developing)
            Place.Unreadable -> emit(Page.Unreadable)
            Place.Bin -> emit(binned(now.language))
            Place.Log -> emit(Page.Log)
            Place.Licences -> emit(Page.Licences)
            Place.Question -> emit(Page.Question)
            Place.Statistics -> room.tally.all.collect { emit(Page.Statistics(it)) }
            Place.HowFar -> darkroom.choice.all.collect { emit(Page.HowFar(it)) }
        }
    }

    private fun front(now: Now): Page {
        val hasAccess = now.access == Access.ALLOWED
        val inBin = room.binned().size
        // A photo that was shared to the app can be looked at without access to the rest.
        val next = room.next()?.takeIf { hasAccess || it.kind == Kind.ASKED }
        val words = next?.let { room.words(it, now.language) }
        return when {
            next != null && words != null ->
                Page.Ready(words, some(next.photos.filter { it.recipe != null }).mapNotNull { developed(it.photo, it.recipe!!, 900) }, inBin)
            !hasAccess -> Page.Access(wasRefused = now.access == Access.REFUSED)
            now.isWorking -> Page.Working(inBin)
            else -> Page.Nothing(inBin, room.hasStarted)
        }
    }

    private suspend fun FlowCollector<Page>.look(place: Place.Look, language: Language) {
        val item = room.shelf[place.id] ?: return
        val key = place.review.current
        val recipe = item.photos.find { it.photo == key }?.recipe ?: return
        val isSeries = item.kind.isSeries
        val look = Page.Look(
            place.review, isSeries, Caption.done(recipe, language), before = null, after = null,
            strip = if (!isSeries) emptyMap() else item.photos.mapNotNull { photo ->
                photo.recipe?.let { developed(photo.photo, it, STRIP_AT) }?.let { photo.photo to it }
            }.toMap(),
        )
        // While the crop is undone the old pictures stay until the new ones are there. Another photo starts empty.
        val shown = page.value as? Page.Look
        if (shown?.review?.current != key) emit(look)
        else emit(look.copy(before = shown.before, after = shown.after, crop = shown.crop))

        val before = picture("before $key ${recipe.crop}") { room.before(place.id, key)?.toBitmap()?.asImageBitmap() }
        val hasCrop = recipe.crop != null || key in place.uncropped
        val whole = if (!hasCrop) null else picture("whole $key") {
            room.original(key)?.let { darkroom.library.picture(it, 320) }?.toBitmap()?.asImageBitmap()
        }
        emit(look.copy(before = before, after = developed(key, recipe, 1600), crop = whole?.let { Cropped(it, recipe.crop) }))
    }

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

    private inline fun picture(name: String, make: () -> ImageBitmap?): ImageBitmap? =
        synchronized(pictures) { pictures[name] } ?: make()?.also { synchronized(pictures) { pictures[name] = it } }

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
    override fun openHowFar() = tap { it.openHowFar() }
    override fun choose(freedom: Freedom) = tap { darkroom.choice.choose(freedom); wake() }
    override fun openBin() = tap { it.openBin() }
    override fun look() = tap { it.look() }
    /** Straight to one that was just made. */
    fun look(id: String) = tap { it.look(id) }
    override fun back() = tap { it.back() }
    override fun pick(photo: String) = tap { it.pick(photo) }
    override fun keep() = tap { it.keep() }
    override fun bin() = tap { it.bin() }
    override fun keepRest() = tap { it.keepRest() }
    override fun toggleCrop() = tap { it.toggleCrop() }
    override fun putBack(id: String) = tap { it.putBack(id) }
    override fun putOneBack() = tap { it.putOneBack() }
    override fun moveOn() = tap { it.moveOn() }

    /** A photo was shared to the app. */
    fun develop(shared: Uri?) = tap { visit -> visit.ask { shared?.let { darkroom.library.hand(it) } } }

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
