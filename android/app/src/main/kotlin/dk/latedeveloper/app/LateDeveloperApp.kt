package dk.latedeveloper.app

import android.app.Activity
import android.app.Application
import android.os.Bundle
import dk.latedeveloper.log.WakeLog
import java.io.File

class LateDeveloperApp : Application(), Application.ActivityLifecycleCallbacks {
    lateinit var log: WakeLog
        private set
    lateinit var phone: PhoneProbe
        private set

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
}
