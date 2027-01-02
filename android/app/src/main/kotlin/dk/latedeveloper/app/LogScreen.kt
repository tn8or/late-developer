package dk.latedeveloper.app

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import dk.latedeveloper.log.Summary
import dk.latedeveloper.log.WakeEntry
import dk.latedeveloper.log.WakeOutcome
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlin.math.roundToInt

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun LogScreen(
    entries: List<WakeEntry>,
    problems: List<String>,
    waitingFor: String?,
    onShare: (List<WakeEntry>) -> Unit,
    onBack: (() -> Unit)? = null,
    onLicences: (() -> Unit)? = null,
    onStatistics: (() -> Unit)? = null,
    onHowFar: (() -> Unit)? = null,
    onPeople: (() -> Unit)? = null,
    onProblem: (() -> Unit)? = null,
) {
    val context = LocalContext.current
    MaterialTheme(if (isSystemInDarkTheme()) dynamicDarkColorScheme(context) else dynamicLightColorScheme(context)) {
        Scaffold(topBar = {
            TopAppBar(
                title = { Text("Late Developer") },
                navigationIcon = { onBack?.let { TextButton(onClick = it) { Text(stringResource(R.string.back)) } } },
                actions = {
                    TextButton(onClick = { onShare(entries) }, enabled = entries.isNotEmpty()) { Text(stringResource(R.string.share_log)) }
                },
            )
        }) { insets ->
            val runs = remember(entries) { entries.filter { it.outcome != WakeOutcome.MARKER } }
            LazyColumn(
                contentPadding = PaddingValues(
                    start = 16.dp, end = 16.dp, top = insets.calculateTopPadding(),
                    bottom = insets.calculateBottomPadding() + 16.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                items(problems) { Problem(it) }
                item { SummaryCard(remember(entries) { Summary.of(entries, System.currentTimeMillis()) }, waitingFor) }
                onProblem?.let { item { TextButton(onClick = it) { Text(stringResource(R.string.error_newest)) } } }
                onHowFar?.let { item { TextButton(onClick = it) { Text(stringResource(R.string.far_title)) } } }
                onPeople?.let { item { TextButton(onClick = it) { Text(stringResource(R.string.people)) } } }
                onStatistics?.let { item { TextButton(onClick = it) { Text(stringResource(R.string.statistics)) } } }
                onLicences?.let { item { TextButton(onClick = it) { Text(stringResource(R.string.licences)) } } }
                item { Text(stringResource(R.string.open_log), style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(top = 8.dp)) }
                if (runs.isEmpty()) {
                    item { Text(stringResource(R.string.log_empty), color = MaterialTheme.colorScheme.onSurfaceVariant) }
                }
                items(runs, key = { it.id }) { RunRow(it) }
            }
        }
    }
}

@Composable
private fun Problem(text: String) {
    Card(
        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.errorContainer),
        modifier = Modifier.fillMaxWidth(),
    ) { Text(text, Modifier.padding(16.dp)) }
}

@Composable
private fun SummaryCard(summary: Summary, waitingFor: String?) {
    Card(Modifier.fillMaxWidth()) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(stringResource(R.string.so_far), style = MaterialTheme.typography.titleMedium)
            Fact(stringResource(R.string.good_days), stringResource(R.string.one_of, summary.goodDays, summary.days))
            Fact(stringResource(R.string.longest_run), duration(summary.longestMillis))
            Fact(stringResource(R.string.in_car), duration(summary.inCarMillis))
            Fact(stringResource(R.string.elsewhere), duration(summary.elsewhereMillis))
            Fact(stringResource(R.string.checks_without_run), stringResource(R.string.one_of, summary.checksOnPowerWithoutRun, summary.checksOnPower))
            Fact(stringResource(R.string.graphics), when {
                summary.gpuTests == 0 -> stringResource(R.string.graphics_not_tried)
                else -> stringResource(R.string.graphics_worked, summary.gpuTests - summary.gpuFailures, summary.gpuTests)
            })
            if (waitingFor != null) Small(stringResource(R.string.next_run, waitingFor))
        }
    }
}

@Composable
private fun Fact(name: String, value: String) {
    Row(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, Arrangement.SpaceBetween) {
        Text(name, Modifier.weight(1f))
        Text(value, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun RunRow(entry: WakeEntry) {
    Column(
        Modifier.fillMaxWidth().semantics(mergeDescendants = true) {},
        verticalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        Fact(started(entry.start), duration(entry.activeMillis))
        Small(facts(entry).joinToString(" · "))
        entry.detail?.let { Small(it) }
        entry.gpu.lastError?.let { Small(stringResource(R.string.graphics_error, it)) }
        HorizontalDivider(Modifier.padding(top = 8.dp))
    }
}

@Composable
private fun Small(text: String) =
    Text(text, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)

@Composable
private fun facts(entry: WakeEntry): List<String> {
    val state = entry.startState
    return listOfNotNull(
        outcome(entry.outcome),
        "Android Auto".takeIf { entry.wasInCar },
        if (state.locked) stringResource(R.string.locked) else stringResource(R.string.unlocked),
        state.batteryLevel?.let { "${(it * 100).roundToInt()}%" },
        if (state.onPower) stringResource(R.string.on_power) else stringResource(R.string.on_battery),
        entry.endState.thermal.takeIf { it != "none" }?.let { stringResource(R.string.heat, heat(it)) },
        entry.longestFreezeMillis.takeIf { it > 0 }?.let { stringResource(R.string.frozen, duration(it)) },
        entry.gpu.takeIf { it.tests > 0 }?.let { stringResource(R.string.graphics_share, it.tests - it.failures, it.tests) },
    )
}

@Composable
private fun outcome(outcome: WakeOutcome): String? = when (outcome) {
    WakeOutcome.RUNNING -> stringResource(R.string.run_running)
    WakeOutcome.FINISHED -> stringResource(R.string.run_finished)
    WakeOutcome.UNPLUGGED -> stringResource(R.string.run_unplugged)
    WakeOutcome.EXPIRED -> stringResource(R.string.run_expired)
    WakeOutcome.KILLED -> stringResource(R.string.run_killed)
    WakeOutcome.MARKER -> null
}

/** The log keeps Android's own word for it, in English. */
@Composable
private fun heat(level: String): String = when (level) {
    "light" -> stringResource(R.string.heat_light)
    "moderate" -> stringResource(R.string.heat_moderate)
    "severe" -> stringResource(R.string.heat_severe)
    "critical" -> stringResource(R.string.heat_critical)
    "emergency" -> stringResource(R.string.heat_emergency)
    "shutdown" -> stringResource(R.string.heat_shutdown)
    else -> level
}

private fun started(millis: Long): String =
    DateTimeFormatter.ofLocalizedDateTime(FormatStyle.MEDIUM, FormatStyle.SHORT)
        .format(Instant.ofEpochMilli(millis).atZone(ZoneId.systemDefault()))

@Composable
private fun duration(millis: Long): String {
    val seconds = millis / 1000
    return when {
        seconds >= 3600 -> stringResource(R.string.hours, seconds / 3600, seconds % 3600 / 60)
        seconds >= 60 -> stringResource(R.string.minutes, seconds / 60, seconds % 60)
        else -> stringResource(R.string.seconds, seconds)
    }
}
