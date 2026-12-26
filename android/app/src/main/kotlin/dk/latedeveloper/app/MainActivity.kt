package dk.latedeveloper.app

import android.app.ActivityManager
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.FileProvider
import dk.latedeveloper.log.Csv
import dk.latedeveloper.log.WakeEntry
import java.io.File

class MainActivity : ComponentActivity() {
    private val app get() = application as LateDeveloperApp
    private var waitingFor by mutableStateOf<String?>(null)
    private var problems by mutableStateOf(emptyList<String>())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val sample = if (BuildConfig.DEBUG && intent.getBooleanExtra("sampleLog", false)) sampleLog() else null
        setContent {
            val entries by app.log.entries.collectAsState()
            val writeError by app.log.writeError.collectAsState()
            LogScreen(
                entries = sample ?: entries,
                problems = problems + listOfNotNull(writeError?.let { "The log could not be saved: $it" }),
                waitingFor = waitingFor,
                onShare = ::share,
            )
        }
    }

    override fun onResume() {
        super.onResume()
        waitingFor = Jobs.waitingFor(this)
        problems = listOfNotNull(
            "Background use is restricted for this app, so Android will not wake it. Allow it under Battery in the app's settings."
                .takeIf { getSystemService(ActivityManager::class.java).isBackgroundRestricted },
            "Battery saver is on, which holds back background work."
                .takeIf { getSystemService(PowerManager::class.java).isPowerSaveMode },
        )
    }

    private fun share(entries: List<WakeEntry>) {
        val file = File(cacheDir, "export/late-developer-log.csv")
        file.parentFile?.mkdirs()
        file.writeText(Csv.export(entries, "${Build.MANUFACTURER} ${Build.MODEL}"))
        val uri = FileProvider.getUriForFile(this, "$packageName.files", file)
        startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).apply {
            type = "text/csv"
            putExtra(Intent.EXTRA_STREAM, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }, null))
    }
}
