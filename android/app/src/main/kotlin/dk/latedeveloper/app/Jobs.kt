package dk.latedeveloper.app

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.content.ComponentName
import android.content.Context
import android.os.Build

/** Asks Android for background time. */
object Jobs {
    /** Two numbers for the same job, because scheduling a number that is running stops the run. */
    private val chargingIds = listOf(1, 2)
    private const val CHECK_ID = 3

    private const val MINUTE = 60_000L

    /** Called whenever the process starts. Everything survives a restart, but not a forced stop. */
    fun scheduleMissing(context: Context) {
        val scheduler = context.getSystemService(JobScheduler::class.java)
        val pending = scheduler.allPendingJobs.map { it.id }
        if (chargingIds.none { it in pending }) scheduler.schedule(charging(context, chargingIds.first()))
        if (CHECK_ID !in pending) {
            scheduler.schedule(JobInfo.Builder(CHECK_ID, ComponentName(context, CheckJob::class.java))
                .setPeriodic(15 * MINUTE)
                .setPersisted(true)
                .build())
        }
    }

    /** Queues the run after the one with [currentId]. */
    fun scheduleNext(context: Context, currentId: Int) {
        context.getSystemService(JobScheduler::class.java)
            .schedule(charging(context, chargingIds.first { it != currentId }))
    }

    /** What the next run is waiting for, or null if nothing is queued or Android is too old to say. */
    fun waitingFor(context: Context): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.BAKLAVA) return null
        val scheduler = context.getSystemService(JobScheduler::class.java)
        val id = scheduler.allPendingJobs.map { it.id }.firstOrNull { it in chargingIds } ?: return null
        return scheduler.getPendingJobReasons(id).map(::pendingName).distinct().joinToString(", ").ifEmpty { null }
    }

    /** Power is the only thing it needs. Not asking for an idle phone is what lets it run in the car. */
    private fun charging(context: Context, id: Int) =
        JobInfo.Builder(id, ComponentName(context, ChargingJob::class.java))
            .setRequiresCharging(true)
            .setPersisted(true)
            .setMinimumLatency(MINUTE)   // a pause, so a run that is stopped at once can't spin
            .build()

    fun stopName(reason: Int) = when (reason) {
        JobParameters.STOP_REASON_CANCELLED_BY_APP -> "cancelled by the app"
        JobParameters.STOP_REASON_PREEMPT -> "made room for another job"
        JobParameters.STOP_REASON_TIMEOUT -> "ran too long"
        JobParameters.STOP_REASON_DEVICE_STATE -> "device state, such as heat"
        JobParameters.STOP_REASON_CONSTRAINT_CHARGING -> "no longer counted as charging"
        JobParameters.STOP_REASON_QUOTA -> "quota used up"
        JobParameters.STOP_REASON_BACKGROUND_RESTRICTION -> "background use is restricted"
        JobParameters.STOP_REASON_APP_STANDBY -> "the app is used too little"
        JobParameters.STOP_REASON_USER -> "stopped by you"
        JobParameters.STOP_REASON_SYSTEM_PROCESSING -> "Android was busy"
        else -> "reason $reason"
    }

    private fun pendingName(reason: Int) = when (reason) {
        JobScheduler.PENDING_JOB_REASON_EXECUTING -> "running now"
        JobScheduler.PENDING_JOB_REASON_CONSTRAINT_CHARGING -> "charging"
        JobScheduler.PENDING_JOB_REASON_CONSTRAINT_MINIMUM_LATENCY -> "a minute's pause"
        JobScheduler.PENDING_JOB_REASON_APP_STANDBY -> "the app being used more"
        JobScheduler.PENDING_JOB_REASON_BACKGROUND_RESTRICTION -> "background use being allowed"
        JobScheduler.PENDING_JOB_REASON_DEVICE_STATE -> "the phone, such as heat or battery saver"
        JobScheduler.PENDING_JOB_REASON_JOB_SCHEDULER_OPTIMIZATION -> "a better moment"
        JobScheduler.PENDING_JOB_REASON_QUOTA -> "a new quota"
        JobScheduler.PENDING_JOB_REASON_USER -> "you, after a forced stop"
        JobScheduler.PENDING_JOB_REASON_UNDEFINED -> "its turn"
        else -> "reason $reason"
    }
}
