package dk.latedeveloper.app

import androidx.compose.ui.graphics.ImageBitmap
import dk.latedeveloper.darkroom.Place
import dk.latedeveloper.darkroom.Copy
import dk.latedeveloper.darkroom.Review
import dk.latedeveloper.darkroom.Setting
import dk.latedeveloper.darkroom.Words
import dk.latedeveloper.rules.DarkroomTime
import dk.latedeveloper.rules.ErrorReport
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
    /** The next find is ready, but has to wait for its time. */
    data class Drying(val inBin: Int = 0, val line: List<Hanging> = emptyList(), val mood: DarkroomTime.Mood = DarkroomTime.Mood.ORDINARY) : Page {
        /** [clarity] goes from 0, too dark to make out, to 1, developed. */
        data class Hanging(val picture: ImageBitmap, val clarity: Double)
    }
    data class Ready(val words: Words, val pictures: List<ImageBitmap>, val inBin: Int = 0) : Page
    data class Look(
        val review: Review,
        val isSeries: Boolean,
        /** All of the photo before, and what was made of it after. Null while they are fetched. */
        val before: ImageBitmap?,
        val after: ImageBitmap?,
        val strip: Map<String, ImageBitmap> = emptyMap(),
        /** How far the copies of those that are kept are. */
        val copies: Map<String, Copy> = emptyMap(),
        /** Everyone he knows in the photo. */
        val named: List<Named> = emptyList(),
        /** Those he would like to know. */
        val strangers: List<Stranger> = emptyList(),
    ) : Page {
        /** [isCorrected] when the user has just said that it isn't them. */
        data class Named(val face: String, val id: String, val name: String, val picture: ImageBitmap?, val isCorrected: Boolean = false)
        /** [likely] when there is only one name it can be. */
        data class Stranger(val face: String, val likely: String?, val picture: ImageBitmap?)
    }
    /** The end of a series. The answers aren't final until the user moves on. */
    data class Done(val id: String, val review: Review) : Page
    /** [hasProblem] when it is known why it failed, so it can be sent. */
    data class Saving(val failed: Boolean = false, val hasProblem: Boolean = false) : Page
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
    /** A setting the user hasn't decided on. [number] of the [count] he asks about now. */
    data class Question(val setting: Setting, val number: Int = 1, val count: Int = 1) : Page
    data class Statistics(val statistics: dk.latedeveloper.rules.Statistics) : Page
    /** The newest error, and all that is sent if the user wants to. */
    data class Problem(val problem: dk.latedeveloper.darkroom.Problem, val canSend: Boolean) : Page
    /** How far the app may go with a photo. */
    data class HowFar(val chosen: Freedom) : Page

    /** Whether he may get to know people and animals. Nothing is looked for before a yes. */
    data object MayHeKnow : Page
    /** The ones with a name. [canAsk] when there is someone new to name. */
    data class People(val known: List<Known>, val canAsk: Boolean) : Page
    /** "Who is this?" [number] of the [count] he asks about now. [hint] when they are in a photo that is ready. */
    data class Who(val group: String, val picture: ImageBitmap?, val photos: Int, val hasOthers: Boolean, val animals: Animals? = null, val number: Int = 1, val count: Int = 1, val hint: Place.Who.Hint? = null) : Page {
        /** Some that look alike, by their id, and the names they may have. The answer goes for those that aren't [leftOut]. */
        data class Animals(val faces: Map<String, ImageBitmap>, val leftOut: Set<String>, val likely: List<Named>)
        data class Named(val id: String, val name: String)
    }
    /** "You know them already." */
    data class WhichOne(val picture: ImageBitmap?, val known: List<Known>) : Page
    /** Named just now. [pictures] are of the one he knew and the one he was told about, or only the new one. */
    data class Met(val name: String, val isNew: Boolean, val pictures: List<ImageBitmap>, val hasMore: Boolean = false) : Page
    /** [faces] are by their id. */
    data class Someone(val who: Known, val faces: Map<String, ImageBitmap>) : Page
    /** Before a name is deleted, or everything without a [name]. */
    data class Forget(val name: String?) : Page
}

/** A person or an animal with a name. */
data class Known(val id: String, val name: String, val photos: Int, val picture: ImageBitmap?, val isHidden: Boolean = false)

/** Everything a page can ask for. */
interface Actions {
    fun askForAccess() = Unit
    fun openLog() = Unit
    fun openLicences() = Unit
    fun openStatistics() = Unit
    fun allowStatistics(yes: Boolean) = Unit
    fun answer(setting: Setting, yes: Boolean) = Unit
    fun openProblem() = Unit
    fun sendProblem(report: ErrorReport) = Unit
    fun openHowFar() = Unit
    fun choose(freedom: Freedom) = Unit
    fun openPeople() = Unit
    fun meetPeople() = Unit
    fun declinePeople() = Unit
    fun openSomeone(id: String) = Unit
    fun openForget(id: String?) = Unit
    fun forget() = Unit
    fun ask() = Unit
    fun leaveOut(face: String) = Unit
    fun name(name: String) = Unit
    fun knowThem() = Unit
    fun join(id: String) = Unit
    fun undoMeeting() = Unit
    fun goOn() = Unit
    fun notNow() = Unit
    fun neverAsk() = Unit
    fun rename(id: String, name: String) = Unit
    fun notThem(face: String, id: String) = Unit
    /** "That isn't Ida" on the photo being looked at, or it is after all. */
    fun correct(face: String, id: String) = Unit
    fun askAbout(face: String) = Unit
    fun hide(id: String, hidden: Boolean) = Unit
    fun openBin() = Unit
    fun look() = Unit
    fun back() = Unit
    fun pick(photo: String) = Unit
    fun keep() = Unit
    fun bin() = Unit
    fun keepRest() = Unit
    /** Sharper pictures of the photo being looked at, for as long as they are collected. */
    fun closeUp(photo: String): Flow<CloseUp> = emptyFlow()
    fun putBack(id: String) = Unit
    fun putOneBack() = Unit
    fun moveOn() = Unit

    companion object None : Actions
}
