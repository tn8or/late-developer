package dk.latedeveloper.app

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import dk.latedeveloper.log.WakeEntry

/** Android remembers why it ended our earlier processes. */
class ExitReasons(context: Context) {
    private val exits: List<ApplicationExitInfo> = context.getSystemService(ActivityManager::class.java)
        .getHistoricalProcessExitReasons(null, 0, 0)

    /** The first exit after the run's last heartbeat. None is kept if the phone itself was switched off. */
    fun explain(entry: WakeEntry): String? = exits
        .filter { it.timestamp >= entry.lastBeat }
        .minByOrNull { it.timestamp }
        ?.let { exit -> listOfNotNull(name(exit.reason), exit.description).joinToString(": ") }

    private fun name(reason: Int) = when (reason) {
        ApplicationExitInfo.REASON_ANR -> "not responding"
        ApplicationExitInfo.REASON_CRASH, ApplicationExitInfo.REASON_CRASH_NATIVE -> "crash"
        ApplicationExitInfo.REASON_DEPENDENCY_DIED -> "something it needed died"
        ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE -> "used too much"
        ApplicationExitInfo.REASON_EXIT_SELF -> "ended itself"
        ApplicationExitInfo.REASON_FREEZER -> "killed while frozen"
        ApplicationExitInfo.REASON_LOW_MEMORY -> "low memory"
        ApplicationExitInfo.REASON_PACKAGE_UPDATED -> "app updated"
        ApplicationExitInfo.REASON_SIGNALED -> "killed by a signal"
        ApplicationExitInfo.REASON_USER_REQUESTED -> "stopped by you"
        ApplicationExitInfo.REASON_USER_STOPPED -> "user stopped"
        ApplicationExitInfo.REASON_OTHER -> "killed by the system"
        else -> "reason $reason"
    }
}
