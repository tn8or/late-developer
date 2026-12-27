package dk.latedeveloper.app

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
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
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import dk.latedeveloper.darkroom.Licences

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun LicencesScreen(onBack: () -> Unit) {
    val context = LocalContext.current
    fun read(file: String) = context.assets.open("licences/$file").bufferedReader().use { it.readText() }
    MaterialTheme(if (isSystemInDarkTheme()) dynamicDarkColorScheme(context) else dynamicLightColorScheme(context)) {
        Scaffold(topBar = {
            TopAppBar(title = { Text(stringResource(R.string.licences)) }, navigationIcon = { TextButton(onClick = onBack) { Text(stringResource(R.string.back)) } })
        }) { insets ->
            val language = languageOf(stringResource(R.string.language))
            val licences = remember(language) { Licences.read(read(Licences.LIST), language) }
            LazyColumn(
                contentPadding = PaddingValues(
                    start = 16.dp, end = 16.dp, top = insets.calculateTopPadding(),
                    bottom = insets.calculateBottomPadding() + 16.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                item { Text(stringResource(R.string.licences_intro)) }
                items(licences, key = { it.file }) { LicenceCard(it, ::read) }
            }
        }
    }
}

@Composable
private fun LicenceCard(licence: Licences.Licence, read: (String) -> String) = Card(Modifier.fillMaxWidth()) {
    var isOpen by rememberSaveable { mutableStateOf(false) }
    Column(Modifier.padding(start = 16.dp, end = 16.dp, top = 16.dp, bottom = 4.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        for (part in licence.parts) Column {
            Text(part.name, style = MaterialTheme.typography.titleMedium)
            Text(part.use, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        // The name of the licence is the button, so a screen reader says which text it opens.
        TextButton(onClick = { isOpen = !isOpen }, contentPadding = PaddingValues(0.dp)) {
            Text(if (isOpen) stringResource(R.string.licence_hide, licence.name) else licence.name)
        }
        if (isOpen) Text(remember { read(licence.file) }, Modifier.padding(bottom = 12.dp), style = MaterialTheme.typography.bodySmall)
    }
}
