package dk.latedeveloper.app

import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.animate
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.unit.toSize
import kotlinx.coroutines.launch

/** The photo before and after, sharp enough to zoom in on. Null until it is ready. */
class CloseUp(val before: ImageBitmap?, val after: ImageBitmap?)

/** How far a photo of the size [photo] is zoomed in on a screen of the size [screen], and how far its middle is from the screen's. */
data class Zoom(val scale: Float = 1f, val offset: Offset = Offset.Zero) {
    /** [by] times closer, with what is at [around] staying there, and then moved by [pan]. Never past the edges of the photo. */
    fun changed(by: Float, around: Offset, pan: Offset, photo: Size, screen: Size): Zoom {
        val new = (scale * by).coerceIn(1f, MOST)
        val centre = around - Offset(screen.width / 2, screen.height / 2)
        val moved = centre - (centre - offset) * (new / scale) + pan
        return Zoom(new, Offset(within(moved.x, photo.width * new - screen.width), within(moved.y, photo.height * new - screen.height)))
    }

    /** Not further than to the edge of what is [outside] the screen. In the middle if nothing is. */
    private fun within(moved: Float, outside: Float) = if (outside <= 0f) 0f else moved.coerceIn(-outside / 2, outside / 2)

    companion object {
        const val MOST = 6f
        /** What a double tap gives. */
        const val TAPPED = 3f

        /** As large as fits on the screen, with a [shape] that is width divided by height. */
        fun fitted(shape: Float, screen: Size): Size {
            val width = minOf(screen.width, screen.height * shape)
            return Size(width, width / shape)
        }
    }
}

/** One photo on the whole screen. Before and after take each other's place, so the same spot can be compared. */
@Composable
internal fun CloseUpPage(photo: String, before: ImageBitmap, after: ImageBitmap, actions: Actions, onClose: () -> Unit) {
    BackHandler(onBack = onClose)
    val sharp by produceState<CloseUp?>(null, photo) { actions.closeUp(photo).collect { value = it } }
    var showsBefore by remember { mutableStateOf(false) }
    var screen by remember { mutableStateOf(Size.Zero) }
    var zoom by remember(screen) { mutableStateOf(Zoom()) }
    val fitted = Zoom.fitted(after.width.toFloat() / after.height, screen)
    val scope = rememberCoroutineScope()

    Box(Modifier.fillMaxSize().background(Color.Black)) {
        Box(
            Modifier.fillMaxSize().onSizeChanged { screen = it.toSize() }
                .pointerInput(screen, fitted) {
                    detectTransformGestures { around, pan, by, _ -> zoom = zoom.changed(by, around, pan, fitted, screen) }
                }
                .pointerInput(screen, fitted) {
                    detectTapGestures(onDoubleTap = { at ->
                        val target = if (zoom.scale > 1f) 1f else Zoom.TAPPED
                        scope.launch {
                            animate(zoom.scale, target) { scale, _ -> zoom = zoom.changed(scale / zoom.scale, at, Offset.Zero, fitted, screen) }
                        }
                    })
                },
            Alignment.Center,
        ) {
            if (screen != Size.Zero) with(LocalDensity.current) {
                Image(
                    if (showsBefore) sharp?.before ?: before else sharp?.after ?: after,
                    stringResource(if (showsBefore) R.string.before else R.string.after),
                    Modifier.size(fitted.width.toDp(), fitted.height.toDp()).graphicsLayer {
                        scaleX = zoom.scale
                        scaleY = zoom.scale
                        translationX = zoom.offset.x
                        translationY = zoom.offset.y
                        clip = true
                    },
                    contentScale = ContentScale.Crop,
                )
            }
        }
        Box(Modifier.safeDrawingPadding().padding(top = 4.dp).background(Color.Black.copy(alpha = 0.5f), CircleShape)) { BackArrow(Color.White, onClose) }
        Row(
            Modifier.align(Alignment.BottomCenter).safeDrawingPadding().padding(16.dp).clip(CircleShape).background(Ink)
                .border(3.dp, Color.White, CircleShape).padding(3.dp).selectableGroup(),
            Arrangement.Center,
        ) {
            Choice(stringResource(R.string.before), showsBefore) { showsBefore = true }
            Choice(stringResource(R.string.after), !showsBefore) { showsBefore = false }
        }
    }
}

@Composable
private fun Choice(name: String, isChosen: Boolean, onChoose: () -> Unit) = Box(
    Modifier.clip(CircleShape).background(if (isChosen) Yellow else Color.Transparent)
        .selectable(isChosen, role = Role.RadioButton, onClick = onChoose).heightIn(min = 48.dp).padding(horizontal = 24.dp),
    Alignment.Center,
) { Text(name, color = if (isChosen) Ink else Color.White, style = body(17.sp, FontWeight.Bold)) }
