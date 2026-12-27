package dk.latedeveloper.photos

import android.os.Looper
import android.util.Log
import org.junit.runner.Description
import org.junit.runner.Result
import org.junit.runner.notification.RunListener
import kotlin.concurrent.thread

/**
 * Ends a test run that stands still, and first notes where every thread is.
 * Without it such a run says nothing until the whole job runs out of time.
 */
class StandstillListener : RunListener() {
    @Volatile private var running: Pair<String, Long>? = null

    override fun testRunStarted(description: Description) {
        thread(isDaemon = true, name = "standstill") {
            while (true) {
                Thread.sleep(5_000)
                val (test, since) = running ?: continue
                if (System.nanoTime() - since < LIMIT) continue
                tell(test)
                Runtime.getRuntime().halt(1)
            }
        }
    }

    override fun testStarted(description: Description) {
        Log.i(TAG, "TEST ${description.displayName}")
        running = description.displayName to System.nanoTime()
    }

    override fun testFinished(description: Description) { running = null }
    override fun testRunFinished(result: Result) { running = null }

    private fun tell(test: String) {
        val memory = Runtime.getRuntime()
        Log.e(TAG, "STANDSTILL $test. Memory: ${(memory.totalMemory() - memory.freeMemory()) shr 20} of ${memory.maxMemory() shr 20} MB")
        for ((thread, steps) in Thread.getAllStackTraces()) {
            Log.e(TAG, "STANDSTILL ${thread.name} (${thread.state})")
            steps.take(60).forEach { Log.e(TAG, "STANDSTILL     at $it") }
        }
        // The main thread can look idle while something holds its messages back.
        Looper.getMainLooper().dump({ Log.e(TAG, "STANDSTILL $it") }, "main ")
        // The log is written by another process, which gets a moment to take it in.
        Thread.sleep(2_000)
    }

    private companion object {
        /** All the tests together take about two minutes. */
        const val LIMIT = 5 * 60 * 1_000_000_000L
    }
}
