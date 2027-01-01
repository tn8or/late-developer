package dk.latedeveloper.app

import android.app.job.JobParameters
import android.app.job.JobService
import dk.latedeveloper.log.WakeEntry
import dk.latedeveloper.log.WakeOutcome
import dk.latedeveloper.log.WakeSource
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import java.util.UUID

/** Notes the state of the phone now and then, so the log also shows power that Android didn't let us use. */
class CheckJob : JobService() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    override fun onStartJob(params: JobParameters): Boolean {
        val app = application as LateDeveloperApp
        app.log.save(WakeEntry(
            id = UUID.randomUUID().toString(), source = WakeSource.CHECK, start = System.currentTimeMillis(),
            outcome = WakeOutcome.MARKER, detail = Jobs.waitingFor(inEnglish())?.let { "next run waits for: $it" },
            startState = app.phone.current()))
        // Photos are often ready in the night. This is what tells of them in the morning.
        scope.launch {
            try {
                app.darkroom.room.countFilm()
                app.tell()
                app.sendStatisticsNow()
            } finally {
                jobFinished(params, false)
            }
        }
        return true
    }

    override fun onStopJob(params: JobParameters) = false

    override fun onDestroy() {
        scope.cancel()
        super.onDestroy()
    }
}
