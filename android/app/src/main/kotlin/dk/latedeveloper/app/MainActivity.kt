package dk.latedeveloper.app

import android.Manifest
import android.app.ActivityManager
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.res.stringResource
import androidx.core.content.FileProvider
import androidx.core.content.IntentCompat
import dk.latedeveloper.log.Csv
import dk.latedeveloper.log.WakeEntry
import dk.latedeveloper.photos.PhoneLibrary
import dk.latedeveloper.rules.Freedom
import java.io.File

class MainActivity : ComponentActivity() {
    private val app get() = application as LateDeveloperApp
    private var waitingFor by mutableStateOf<String?>(null)
    private var problems by mutableStateOf(emptyList<String>())

    private val ask = registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { checkAccess(hasAsked = true) }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        if (BuildConfig.DEBUG && intent.getBooleanExtra("sampleLog", false)) {
            val sample = sampleLog()
            setContent { LogScreen(sample, problems, waitingFor, ::share) }
            return
        }
        if (savedInstanceState == null) open(intent)
        setContent {
            // Nothing is drawn until the photos are loaded, which can take a moment with a large library.
            val photos = produceState<PhotoModel?>(null) { value = app.photos.await() }.value ?: return@setContent
            val actions = remember(photos) {
                object : Actions by photos {
                    override fun askForAccess() = this@MainActivity.askForAccess()
                }
            }
            val page by photos.page.collectAsState()
            val now = page ?: return@setContent
            LaunchedEffect(now is Page.Working || now is Page.Look, now is Page.Log || now is Page.Licences || now is Page.Statistics || now is Page.Problem) { colourBars(now) }
            BackHandler(enabled = now !is Page.Access && now !is Page.Working && now !is Page.Nothing && now !is Page.Ready, onBack = actions::back)
            when (now) {
                Page.Log -> Log(actions)
                Page.Licences -> LicencesScreen(actions::back)
                is Page.Statistics -> StatisticsScreen(now.statistics, actions)
                is Page.Problem -> ProblemScreen(now, actions)
                else -> PhotoPage(now, actions)
            }
            OneMoreRoundButton(now)
        }
    }

    @Composable
    private fun Log(actions: Actions) {
        val entries by app.log.entries.collectAsState()
        val problem by app.darkroom.room.problems.newest.collectAsState()
        val writeError by app.log.writeError.collectAsState()
        LogScreen(
            entries = entries,
            problems = problems + listOfNotNull(writeError?.let { stringResource(R.string.log_not_saved, it) }),
            waitingFor = waitingFor,
            onShare = ::share,
            onBack = actions::back,
            onLicences = actions::openLicences,
            onStatistics = actions::openStatistics,
            onPeople = actions::openPeople,
            onProblem = (actions::openProblem).takeIf { problem != null },
            onHowFar = (actions::openHowFar).takeIf { Freedom.isChoice },
        )
    }

    /** Dark signs on the bright pages, light ones in the darkroom, and the phone's own choice for the pages under the log. */
    private fun colourBars(page: Page) {
        val style = when (page) {
            Page.Log, Page.Licences, is Page.Statistics, is Page.Problem -> SystemBarStyle.auto(Color.TRANSPARENT, Color.TRANSPARENT)
            is Page.Working, is Page.Look -> SystemBarStyle.dark(Color.TRANSPARENT)
            else -> SystemBarStyle.light(Color.TRANSPARENT, Color.TRANSPARENT)
        }
        enableEdgeToEdge(style, style)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        open(intent)
    }

    private fun open(intent: Intent) {
        // From the notification.
        if (intent.getBooleanExtra(LOOK, false)) app.withPhotos { it.look() }
        // Android repeats an old intent when the app is opened from the list of recent apps.
        val isOld = intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0
        if (intent.action != Intent.ACTION_SEND || isOld) return
        val shared = IntentCompat.getParcelableExtra(intent, Intent.EXTRA_STREAM, Uri::class.java)
        app.withPhotos { it.develop(shared) }
    }

    private fun askForAccess() {
        if (app.access.value == Access.REFUSED) {
            startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null)))
            return
        }
        val notify = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) listOf(Manifest.permission.POST_NOTIFICATIONS) else emptyList()
        ask.launch((PhoneLibrary.permissions + notify).toTypedArray())
    }

    private fun checkAccess(hasAsked: Boolean = false) {
        val access = app.access
        access.value = when {
            PhoneLibrary.hasAccess(this) -> Access.ALLOWED
            // Android asks twice at most. After that it answers no by itself.
            hasAsked && !shouldShowRequestPermissionRationale(PhoneLibrary.permissions.first()) -> Access.REFUSED
            access.value == Access.REFUSED -> Access.REFUSED
            else -> Access.NOT_YET
        }
        if (access.value == Access.ALLOWED) app.wakeDarkroom()
    }

    override fun onStart() {
        super.onStart()
        app.withPhotos { it.arrive() }
        checkAccess()
        Telling.clear(this)
        app.sendStatistics()
    }

    override fun onStop() {
        super.onStop()
        if (!isChangingConfigurations) app.withPhotos { it.leave() }
    }

    override fun onResume() {
        super.onResume()
        waitingFor = Jobs.waitingFor(this)
        problems = listOfNotNull(
            getString(R.string.problem_restricted)
                .takeIf { getSystemService(ActivityManager::class.java).isBackgroundRestricted },
            getString(R.string.problem_battery_saver)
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

    companion object {
        const val LOOK = "look"
    }
}
