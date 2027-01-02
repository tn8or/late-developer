package dk.latedeveloper.app

import android.app.Activity
import android.app.Application
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.res.Configuration
import android.os.Bundle
import androidx.core.content.ContextCompat
import dk.latedeveloper.darkroom.Darkroom
import dk.latedeveloper.darkroom.Mail
import dk.latedeveloper.darkroom.Problems
import dk.latedeveloper.log.WakeLog
import dk.latedeveloper.log.WakeRun
import dk.latedeveloper.photos.PhoneDarkroom
import dk.latedeveloper.rules.ErrorReport
import dk.latedeveloper.rules.Language
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import java.io.File
import java.time.LocalDate
import java.time.ZoneId

class LateDeveloperApp : Application(), Application.ActivityLifecycleCallbacks {
    lateinit var log: WakeLog
        private set
    lateinit var phone: PhoneProbe
        private set

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    /** More than one can ask for work at the same time. */
    private val workers = MutableStateFlow(0)
    private val isWorking = workers.map { it > 0 }.stateIn(scope, SharingStarted.Eagerly, false)
    val access = MutableStateFlow(Access.ALLOWED)
    /** Can change while the app runs. */
    private val language = MutableStateFlow(Language.ENGLISH)
    /** What he says about yesterday has to be told again when it changes. */
    private val today = MutableStateFlow(today())

    /** Reads everything that was ever looked at, so never ask for it on the main thread. */
    val darkroom by lazy { PhoneDarkroom(this) }
    /** Not loaded until something needs it. */
    val photos: Deferred<PhotoModel> = scope.async(Dispatchers.IO, CoroutineStart.LAZY) { PhotoModel(darkroom, scope, isWorking, access, language, today, ::wakeDarkroom, errorMail()) }
    private val moreToDo = Channel<Unit>(Channel.CONFLATED)

    /** Whether the app is on screen. A run that you watch says nothing about the background. */
    @Volatile var isVisible = false
        private set
    private var startedActivities = 0

    override fun onCreate() {
        super.onCreate()
        language.value = language()
        phone = PhoneProbe(this)
        val exits = ExitReasons(this)
        log = WakeLog(File(filesDir, "wake-log"), exits::explain)
        registerActivityLifecycleCallbacks(this)
        // The app can stay open past midnight.
        val newDay = IntentFilter(Intent.ACTION_DATE_CHANGED).apply {
            addAction(Intent.ACTION_TIME_CHANGED)
            addAction(Intent.ACTION_TIMEZONE_CHANGED)
        }
        ContextCompat.registerReceiver(this, object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) { today.value = today() }
        }, newDay, ContextCompat.RECEIVER_NOT_EXPORTED)
        Jobs.scheduleMissing(this)
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        language.value = language()
    }

    private fun today(): Pair<LocalDate, ZoneId> = ZoneId.systemDefault().let { LocalDate.now(it) to it }

    /** Works in the darkroom until it is cancelled, which can happen at any moment. What it did goes in the log. */
    suspend fun develop(run: WakeRun) {
        while (true) {
            try {
                atWork { darkroom.room.run { step ->
                    run.note { if (step == Darkroom.Step.LOOKED) it.copy(looked = it.looked + 1) else it.copy(developed = it.developed + 1) }
                } }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                // Where it went wrong, but not the message: that can name a photo, and the log gets shared.
                val error = Problems.name(e)
                run.note { it.copy(error = error) }
                darkroom.room.problems.note("developing: $error")
            }
            tell()
            withTimeoutOrNull(PAUSE) { moreToDo.receive() }
        }
    }

    /** Null in a version that can't send errors. */
    private fun errorMail(): (suspend (ErrorReport) -> Boolean)? {
        val mail = Mail(BuildConfig.ERRORS_ADDRESS.ifEmpty { return null })
        return { error -> mail.send(error) }
    }

    /** The screen shows that he is working for as long as [work] takes. */
    suspend fun <T> atWork(work: suspend () -> T): T {
        workers.update { it + 1 }
        try { return work() } finally { workers.update { it - 1 } }
    }

    /** As soon as the photos are loaded. */
    fun withPhotos(step: (PhotoModel) -> Unit) { scope.launch { step(photos.await()) } }

    /** There may be new photos to work on, so a run that is pausing carries on. */
    fun wakeDarkroom() { moreToDo.trySend(Unit) }

    /** Notifies the user if something is ready and it is a good time. */
    fun tell() {
        if (isVisible || !Telling.isAllowed(this)) return
        darkroom.room.tell(language())?.let { Telling.show(this, it) }
        // The app may have been opened while the picture was loaded, after it cleared what was there.
        if (isVisible) Telling.clear(this)
    }

    /** The anonymous statistics, if the user said yes and a week has passed. */
    fun sendStatistics() { scope.launch { sendStatisticsNow() } }

    suspend fun sendStatisticsNow() {
        val address = BuildConfig.STATISTICS_ADDRESS.ifEmpty { return }
        val version = Mail.version(BuildConfig.VERSION_NAME) ?: return
        darkroom.room.sendStatistics(version, Mail(address)::send)
    }

    override fun onActivityStarted(activity: Activity) = count(+1)
    override fun onActivityStopped(activity: Activity) = count(-1)

    private fun count(change: Int) {
        startedActivities += change
        today.value = today()
        isVisible = startedActivities > 0
    }

    override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) = Unit
    override fun onActivityResumed(activity: Activity) = Unit
    override fun onActivityPaused(activity: Activity) = Unit
    override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) = Unit
    override fun onActivityDestroyed(activity: Activity) = Unit

    private companion object {
        const val PAUSE = 10 * 60_000L
    }
}
