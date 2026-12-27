package dk.latedeveloper.app

import androidx.compose.foundation.layout.BoxScope
import androidx.compose.runtime.Composable

/** Only debug builds have the button. Goes away with it (LATE-72). */
@Suppress("UnusedReceiverParameter")
@Composable
fun BoxScope.OneMoreRoundButton(@Suppress("UNUSED_PARAMETER") page: Page) = Unit
