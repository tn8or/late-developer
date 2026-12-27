package dk.latedeveloper.app

import androidx.annotation.StringRes
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.selection.toggleable
import androidx.compose.material3.Card
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import dk.latedeveloper.rules.Edit
import dk.latedeveloper.rules.Statistics

/** Turns the anonymous statistics on and off, and shows everything that is waiting to be sent. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun StatisticsScreen(statistics: Statistics, actions: Actions) {
    val context = LocalContext.current
    val isOn = statistics.choice == true
    MaterialTheme(if (isSystemInDarkTheme()) dynamicDarkColorScheme(context) else dynamicLightColorScheme(context)) {
        Scaffold(topBar = {
            TopAppBar(title = { Text(stringResource(R.string.statistics)) }, navigationIcon = { TextButton(onClick = actions::back) { Text(stringResource(R.string.back)) } })
        }) { insets ->
            LazyColumn(
                contentPadding = PaddingValues(
                    start = 16.dp, end = 16.dp, top = insets.calculateTopPadding(),
                    bottom = insets.calculateBottomPadding() + 16.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                item {
                    Row(
                        Modifier.fillMaxWidth().heightIn(min = 56.dp).toggleable(isOn, role = Role.Switch, onValueChange = actions::allowStatistics),
                        Arrangement.spacedBy(16.dp), Alignment.CenterVertically,
                    ) {
                        Text(stringResource(R.string.statistics_send), Modifier.weight(1f), style = MaterialTheme.typography.titleMedium)
                        Switch(isOn, onCheckedChange = null)
                    }
                }
                item { Text(stringResource(R.string.statistics_what)) }
                item { Text(stringResource(R.string.statistics_never)) }
                item { val policy = policy(); TextButton(onClick = policy) { Text(stringResource(R.string.policy)) } }
                if (statistics.edits.isEmpty()) item { Text(stringResource(R.string.statistics_none)) }
                else {
                    item { Text(stringResource(R.string.statistics_waiting), style = MaterialTheme.typography.titleMedium) }
                    items(statistics.edits) { EditCard(it) }
                    item { Text(stringResource(R.string.statistics_with, BuildConfig.VERSION_NAME), style = MaterialTheme.typography.bodySmall) }
                }
            }
        }
    }
}

@Composable
private fun EditCard(edit: Edit) = Card(Modifier.fillMaxWidth()) {
    Column(Modifier.padding(16.dp), Arrangement.spacedBy(4.dp)) {
        Text(pluralStringResource(R.plurals.statistics_photos, edit.count, edit.count), style = MaterialTheme.typography.titleSmall)
        Text(stringResource(
            R.string.statistics_edit,
            name(edit.style)?.let { stringResource(it) } ?: edit.style,
            stringResource(when (edit.light) {
                Edit.Light.DARKER -> R.string.statistics_darker
                Edit.Light.LITTLE -> R.string.statistics_little
                Edit.Light.SOME -> R.string.statistics_some
                Edit.Light.MUCH -> R.string.statistics_much
            }),
            stringResource(when (edit.colour) {
                Edit.Colour.LITTLE -> R.string.statistics_little
                Edit.Colour.SOME -> R.string.statistics_some
                Edit.Colour.MUCH -> R.string.statistics_much
            }),
            stringResource(when (edit.crop) {
                Edit.Crop.NONE -> R.string.statistics_no_crop
                Edit.Crop.LITTLE -> R.string.statistics_little
                Edit.Crop.MUCH -> R.string.statistics_much
                Edit.Crop.UNDONE -> R.string.statistics_undone
            }),
            stringResource(if (edit.series) R.string.statistics_series else R.string.statistics_single),
            stringResource(if (edit.kept) R.string.statistics_kept else R.string.statistics_binned),
        ))
    }
}

/** By the word that is sent, so a style without a name here is shown as that word. */
@StringRes private fun name(style: String): Int? = when (style) {
    "muted" -> R.string.statistics_muted
    "warm" -> R.string.statistics_warm
    "cool" -> R.string.statistics_cool
    "mono" -> R.string.statistics_mono
    "vivid" -> R.string.statistics_vivid
    else -> null
}

/** Opens the privacy policy in the browser. */
@Composable
fun policy(): () -> Unit {
    val browser = LocalUriHandler.current
    val address = stringResource(R.string.policy_address)
    // Without a browser there is nothing to open it in.
    return { try { browser.openUri(address) } catch (_: IllegalArgumentException) { } }
}
