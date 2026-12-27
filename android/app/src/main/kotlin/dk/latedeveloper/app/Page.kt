package dk.latedeveloper.app

import androidx.compose.ui.graphics.ImageBitmap
import dk.latedeveloper.darkroom.Review
import dk.latedeveloper.darkroom.Words
import dk.latedeveloper.rules.Crop
import dk.latedeveloper.rules.Freedom
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.emptyFlow

/** What is on screen. Plain values, so every page can be drawn in a test. */
sealed interface Page {
    /** [wasRefused] when Android no longer asks, and it has to be changed in the settings. */
    data class Access(val wasRefused: Boolean) : Page
    data class Working(val inBin: Int = 0) : Page
    /** [hasStarted] when at least one photo in the library has been looked at. */
    data class Nothing(val inBin: Int = 0, val hasStarted: Boolean = true) : Page
    data class Ready(val words: Words, val pictures: List<ImageBitmap>, val inBin: Int = 0) : Page
    data class Look(
        val review: Review,
        val isSeries: Boolean,
        val line: String,
        /** The same part of the photo before and after, or all of it before if it was turned. Null while they are fetched. */
        val before: ImageBitmap?,
        val after: ImageBitmap?,
        val crop: Cropped? = null,
        val strip: Map<String, ImageBitmap> = emptyMap(),
    ) : Page
    /** The end of a series. Nothing is saved or binned until the user moves on. */
    data class Done(val id: String, val review: Review) : Page
    data class Saving(val failed: Boolean = false) : Page
    data object Kept : Page
    data class Binned(val id: String) : Page
    /** Something from the bin is being developed again. */
    data object Fetching : Page
    /** A photo that was shared to the app is being developed. */
    data object Developing : Page
    /** What was shared can't be read as a photo. */
    data object Unreadable : Page
    data class Bin(val items: List<Item>) : Page {
        data class Item(val id: String, val words: String, val picture: ImageBitmap?)
    }
    data object Log : Page
    data object Licences : Page
    /** Whether the app may send anonymous statistics. */
    data object Question : Page
    data class Statistics(val statistics: dk.latedeveloper.rules.Statistics) : Page
    /** How far the app may go with a photo. */
    data class HowFar(val chosen: Freedom) : Page
}

/** The whole photo, small, and the part that was kept. No [crop] once the user has undone it. */
data class Cropped(val whole: ImageBitmap, val crop: Crop?)

/** Everything a page can ask for. */
interface Actions {
    fun askForAccess() = Unit
    fun openLog() = Unit
    fun openLicences() = Unit
    fun openStatistics() = Unit
    fun allowStatistics(yes: Boolean) = Unit
    fun openHowFar() = Unit
    fun choose(freedom: Freedom) = Unit
    fun openBin() = Unit
    fun look() = Unit
    fun back() = Unit
    fun pick(photo: String) = Unit
    fun keep() = Unit
    fun bin() = Unit
    fun keepRest() = Unit
    fun toggleCrop() = Unit
    /** Sharper pictures of the photo being looked at, for as long as they are collected. */
    fun closeUp(photo: String): Flow<CloseUp> = emptyFlow()
    fun putBack(id: String) = Unit
    fun putOneBack() = Unit
    fun moveOn() = Unit

    companion object None : Actions
}
