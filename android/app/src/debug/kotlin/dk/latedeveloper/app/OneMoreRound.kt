package dk.latedeveloper.app

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dk.latedeveloper.darkroom.Round
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch

/**
 * Starts a round right away, also on battery and when enough is waiting. Only for testing: release builds have
 * an empty one instead, and both go away when the app leaves testing (LATE-72).
 */
@Composable
fun BoxScope.OneMoreRoundButton(page: Page) {
    if (page !is Page.Working && page !is Page.Nothing && page !is Page.Ready) return
    val app = LocalContext.current.applicationContext as LateDeveloperApp
    val label by Rounds.label.collectAsState()
    Box(
        Modifier.align(Alignment.TopStart).safeDrawingPadding().padding(start = 12.dp).heightIn(min = 48.dp).widthIn(max = 180.dp)
            .clickable(enabled = label != R.string.round_running, role = Role.Button) { Rounds.start(app) }
            .semantics { liveRegion = LiveRegionMode.Polite }.padding(horizontal = 12.dp),
        Alignment.CenterStart,
    ) {
        Text(
            stringResource(label), color = if (page is Page.Working) Color(0xFFFFC2B5) else Ink,
            style = TextStyle(fontFamily = FontFamily(Font(R.font.figtree_bold)), fontSize = 16.sp, lineHeight = 20.sp),
        )
    }
}

private object Rounds {
    private val scope = CoroutineScope(Dispatchers.Default)
    val label = MutableStateFlow(R.string.round_start)

    fun start(app: LateDeveloperApp) {
        // What the last one ended with may still be shown.
        val before = label.value
        if (before == R.string.round_running || !label.compareAndSet(before, R.string.round_running)) return
        scope.launch {
            val result = runCatching { app.atWork { app.darkroom.room.oneMoreRound() } }.getOrDefault(Round.Stopped)
            val said = when (result) {
                is Round.Found -> {
                    app.withPhotos { it.look(result.id) }
                    R.string.round_start
                }
                Round.Nothing -> R.string.round_nothing
                Round.Stopped -> R.string.round_stopped
            }
            label.value = said
            delay(10_000)
            label.compareAndSet(said, R.string.round_start)
        }
    }
}
