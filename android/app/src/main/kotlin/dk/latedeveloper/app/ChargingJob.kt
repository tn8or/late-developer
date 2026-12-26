package dk.latedeveloper.app

import android.app.job.JobParameters
import android.app.job.JobService
import dk.latedeveloper.log.WakeRun
import dk.latedeveloper.log.WakeSource
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

/** The run that matters: stays alive on power for as long as Android allows, up to 30 minutes at a time. */
class ChargingJob : JobService() {
    private var scope: CoroutineScope? = null
    private var run: WakeRun? = null

    override fun onStartJob(params: JobParameters): Boolean {
        if (run != null) return false   // one at a time; the one that is running queues the next

        val app = application as LateDeveloperApp
        val run = WakeRun(app.log, WakeSource.CHARGING, LIMIT, state = app.phone::current).also { this.run = it }
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default).also { this.scope = it }
        scope.launch {
            run.keepAlive()
            launch(Dispatchers.Main) { if (end(params)) jobFinished(params, false) }
        }
        scope.launch {
            // On a separate track, so a graphics driver that hangs can't stop the heartbeat.
            while (isActive) {
                if (!app.isVisible) run.add(GpuProbe.run())
                delay(GPU_INTERVAL)
            }
        }
        scope.launch { app.develop(run) }
        return true
    }

    override fun onStopJob(params: JobParameters): Boolean {
        run?.stop(Jobs.stopName(params.stopReason),
            noLongerCharging = params.stopReason == JobParameters.STOP_REASON_CONSTRAINT_CHARGING)
        end(params)
        return false   // the next one is already queued, without the growing delay of a retry
    }

    /** False if the run had already ended. */
    private fun end(params: JobParameters): Boolean {
        if (run == null) return false
        run = null
        scope?.cancel()
        scope = null
        Jobs.scheduleNext(this, params.jobId)
        return true
    }

    private companion object {
        const val LIMIT = 30 * 60_000L
        const val GPU_INTERVAL = 60_000L
    }
}
