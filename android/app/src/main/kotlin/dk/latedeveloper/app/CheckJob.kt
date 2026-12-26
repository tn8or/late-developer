package dk.latedeveloper.app

import android.app.job.JobParameters
import android.app.job.JobService
import dk.latedeveloper.log.WakeEntry
import dk.latedeveloper.log.WakeOutcome
import dk.latedeveloper.log.WakeSource
import java.util.UUID

/** Notes the state of the phone now and then, so the log also shows power that Android didn't let us use. */
class CheckJob : JobService() {
    override fun onStartJob(params: JobParameters): Boolean {
        val app = application as LateDeveloperApp
        app.log.save(WakeEntry(
            id = UUID.randomUUID().toString(), source = WakeSource.CHECK, start = System.currentTimeMillis(),
            outcome = WakeOutcome.MARKER, detail = Jobs.waitingFor(this)?.let { "next run waits for: $it" },
            startState = app.phone.current()))
        return false
    }

    override fun onStopJob(params: JobParameters) = false
}
