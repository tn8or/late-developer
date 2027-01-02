package dk.latedeveloper.app

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.material3.Button
import androidx.compose.material3.Card
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import dk.latedeveloper.darkroom.Problem

/** Shows all of an error, and sends it to the developer if the user presses the button. Never by itself. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ProblemScreen(page: Page.Problem, actions: Actions) {
    val context = LocalContext.current
    val report = page.problem.report
    MaterialTheme(if (isSystemInDarkTheme()) dynamicDarkColorScheme(context) else dynamicLightColorScheme(context)) {
        Scaffold(topBar = {
            TopAppBar(title = { Text(stringResource(R.string.error_title)) }, navigationIcon = { TextButton(onClick = actions::back) { Text(stringResource(R.string.back)) } })
        }) { insets ->
            LazyColumn(
                contentPadding = PaddingValues(
                    start = 16.dp, end = 16.dp, top = insets.calculateTopPadding(),
                    bottom = insets.calculateBottomPadding() + 16.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                item { Text(stringResource(R.string.error_what)) }
                item { Text(stringResource(R.string.error_never)) }
                item { val policy = policy(); TextButton(onClick = policy) { Text(stringResource(R.string.policy)) } }
                item { Text(stringResource(R.string.error_text), style = MaterialTheme.typography.titleMedium) }
                item {
                    Card(Modifier.fillMaxWidth()) {
                        SelectionContainer { Text(report.text, Modifier.padding(16.dp), fontFamily = FontFamily.Monospace, style = MaterialTheme.typography.bodySmall) }
                    }
                }
                item { Text(stringResource(R.string.error_with), style = MaterialTheme.typography.titleMedium) }
                item {
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Fact(stringResource(R.string.error_device), report.model)
                        Fact(stringResource(R.string.error_system), "Android ${report.system}")
                        Fact(stringResource(R.string.error_app), "${report.app} (${report.build})")
                    }
                }
                item { Send(page, actions) }
            }
        }
    }
}

@Composable
private fun Send(page: Page.Problem, actions: Actions) = Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
    val sending = page.problem.sending
    when {
        sending == Problem.Sending.SENT -> Text(stringResource(R.string.error_sent))
        !page.canSend -> Text(stringResource(R.string.error_cannot))
        else -> {
            Button(onClick = { actions.sendProblem(page.problem.report) }, Modifier.fillMaxWidth(), enabled = sending != Problem.Sending.GOING) {
                Text(stringResource(R.string.error_send))
            }
            if (sending == Problem.Sending.FAILED) Text(stringResource(R.string.error_failed))
        }
    }
}

@Composable
private fun Fact(name: String, value: String) = Row(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, Arrangement.SpaceBetween) {
    Text(name, Modifier.weight(1f))
    Text(value, color = MaterialTheme.colorScheme.onSurfaceVariant)
}
