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
) {
    val context = LocalContext.current
    MaterialTheme(if (isSystemInDarkTheme()) dynamicDarkColorScheme(context) else dynamicLightColorScheme(context)) {
        Scaffold(topBar = {
            TopAppBar(
                title = { Text("Late Developer") },
                navigationIcon = { onBack?.let { TextButton(onClick = it) { Text("Back") } } },
                actions = {
                    TextButton(onClick = { onShare(entries) }, enabled = entries.isNotEmpty()) { Text("Share log") }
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
                onStatistics?.let { item { TextButton(onClick = it) { Text(stringResource(R.string.statistics)) } } }
                onLicences?.let { item { TextButton(onClick = it) { Text("Licences") } } }
                item { Text("Log", style = MaterialTheme.typography.titleMedium, modifier = Modifier.padding(top = 8.dp)) }
                if (runs.isEmpty()) {
                    item { Text("Nothing yet. Plug in and go and do something else.", color = MaterialTheme.colorScheme.onSurfaceVariant) }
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
            Text("So far", style = MaterialTheme.typography.titleMedium)
            Fact("Days with 10+ minutes", "${summary.goodDays} of ${summary.days}")
            Fact("Longest run", duration(summary.longestMillis))
            Fact("On Android Auto", duration(summary.inCarMillis))
            Fact("Everywhere else", duration(summary.elsewhereMillis))
            Fact("Checks on power without a run", "${summary.checksOnPowerWithoutRun} of ${summary.checksOnPower}")
            Fact("Graphics chip off screen", when {
                summary.gpuTests == 0 -> "not tried"
                else -> "worked ${summary.gpuTests - summary.gpuFailures} of ${summary.gpuTests}"
            })
            if (waitingFor != null) Small("Next run: $waitingFor")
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
        entry.gpu.lastError?.let { Small("Graphics chip: $it") }
        HorizontalDivider(Modifier.padding(top = 8.dp))
    }
}

@Composable
private fun Small(text: String) =
    Text(text, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)

private fun facts(entry: WakeEntry): List<String> {
    val state = entry.startState
    return listOfNotNull(
        outcome(entry.outcome),
        "Android Auto".takeIf { entry.wasInCar },
        if (state.locked) "locked" else "unlocked",
        state.batteryLevel?.let { "${(it * 100).roundToInt()}%" },
        if (state.onPower) "on power" else "on battery",
        entry.endState.thermal.takeIf { it != "none" }?.let { "heat: $it" },
        entry.longestFreezeMillis.takeIf { it > 0 }?.let { "frozen up to ${duration(it)}" },
        entry.gpu.takeIf { it.tests > 0 }?.let { "graphics chip ${it.tests - it.failures}/${it.tests}" },
    )
}

private fun outcome(outcome: WakeOutcome): String? = when (outcome) {
    WakeOutcome.RUNNING -> "running now"
    WakeOutcome.FINISHED -> "ran to our own limit"
    WakeOutcome.UNPLUGGED -> "stopped when unplugged"
    WakeOutcome.EXPIRED -> "stopped by Android"
    WakeOutcome.KILLED -> "ended without warning"
    WakeOutcome.MARKER -> null
}

private fun started(millis: Long): String =
    DateTimeFormatter.ofLocalizedDateTime(FormatStyle.MEDIUM, FormatStyle.SHORT)
        .format(Instant.ofEpochMilli(millis).atZone(ZoneId.systemDefault()))

private fun duration(millis: Long): String {
    val seconds = millis / 1000
    return when {
        seconds >= 3600 -> "${seconds / 3600} h ${seconds % 3600 / 60} min"
        seconds >= 60 -> "${seconds / 60} min ${seconds % 60} s"
        else -> "$seconds s"
    }
}
