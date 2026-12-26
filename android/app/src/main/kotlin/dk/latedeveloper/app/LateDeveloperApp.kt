package dk.latedeveloper.app

import android.app.Activity
import android.app.Application
import android.os.Bundle
import dk.latedeveloper.darkroom.Darkroom
import dk.latedeveloper.log.WakeLog
import dk.latedeveloper.log.WakeRun
import dk.latedeveloper.photos.PhoneDarkroom
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.withTimeoutOrNull
import java.io.File

class LateDeveloperApp : Application(), Application.ActivityLifecycleCallbacks {
    lateinit var log: WakeLog
        private set
    lateinit var phone: PhoneProbe
        private set

    /** Reads the whole buffer, so it waits until something needs it. */
    val darkroom by lazy { PhoneDarkroom(this) }
    val photos by lazy { PhotoModel(darkroom, scope, isWorking) }
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private val isWorking = MutableStateFlow(false)
    private val moreToDo = Channel<Unit>(Channel.CONFLATED)

    /** Whether the app is on screen. A run that you watch says nothing about the background. */
    @Volatile var isVisible = false
        private set
    private var startedActivities = 0

    override fun onCreate() {
        super.onCreate()
        phone = PhoneProbe(this)
        val exits = ExitReasons(this)
        log = WakeLog(File(filesDir, "wake-log"), exits::explain)
        registerActivityLifecycleCallbacks(this)
        Jobs.scheduleMissing(this)
    }

    /** Works in the darkroom until it is cancelled, which can happen at any moment. What it did goes in the log. */
    suspend fun develop(run: WakeRun) {
        while (true) {
            isWorking.value = true
            try {
                darkroom.room.run { step ->
                    run.note { if (step == Darkroom.Step.LOOKED) it.copy(looked = it.looked + 1) else it.copy(developed = it.developed + 1) }
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                // Where it went wrong, but not the message: that can name a photo, and the log gets shared.
                val place = e.stackTrace.firstOrNull { it.className.startsWith("dk.latedeveloper") }
                run.note { it.copy(error = "${e.javaClass.simpleName} at ${place?.fileName}:${place?.lineNumber}") }
            } finally {
                isWorking.value = false
            }
            tell()
            withTimeoutOrNull(PAUSE) { moreToDo.receive() }
        }
    }

    /** There may be new photos to work on, so a run that is pausing carries on. */
    fun wakeDarkroom() { moreToDo.trySend(Unit) }

    /** Notifies the user if something is ready and it is a good time. */
    fun tell() {
        if (!isVisible && Telling.isAllowed(this)) darkroom.room.tell()?.let { Telling.show(this, it) }
    }

    override fun onActivityStarted(activity: Activity) = count(+1)
    override fun onActivityStopped(activity: Activity) = count(-1)

    private fun count(change: Int) {
        startedActivities += change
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
