package dk.latedeveloper.app

import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.MutableFloatState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.LineBreak
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dk.latedeveloper.darkroom.Copy
import dk.latedeveloper.darkroom.Setting
import dk.latedeveloper.rules.Caption
import dk.latedeveloper.rules.DarkroomTime
import dk.latedeveloper.rules.Freedom
import kotlinx.coroutines.delay

private val Loud = FontFamily(Font(R.font.bagel_fat_one))
private val Plain = FontFamily(Font(R.font.figtree_medium, FontWeight.Medium), Font(R.font.figtree_bold, FontWeight.Bold))

internal val Pink = Color(0xFFFFB3CB)
internal val Coral = Color(0xFFFF8D78)
internal val Mint = Color(0xFF9ADBD3)
private val SafeLight = Color(0xFFFFC2B5)
internal val Rounded = RoundedCornerShape(16.dp)

@Composable
fun PhotoPage(page: Page, actions: Actions) {
    when (page) {
        is Page.Access -> AccessPage(page, actions)
        is Page.Working -> WorkingPage(page, actions)
        is Page.Nothing -> Scene(
            Mint, Color(0xFF6FC4BA),
            stringResource(if (page.hasStarted) R.string.nothing_title else R.string.not_started_title),
            stringResource(if (page.hasStarted) R.string.nothing_line else R.string.not_started_line),
            Mood.ASLEEP, corner = { Corner(page.inBin, Ink, actions) },
        ) {}
        is Page.Drying -> DryingPage(page, actions)
        is Page.Ready -> ReadyPage(page, actions)
        is Page.Look -> LookPage(page, actions)
        is Page.Done -> DonePage(page, actions)
        is Page.Saving ->
            if (page.failed) Scene(Pink, Color(0xFFFF8FB2), stringResource(R.string.not_saved_title), stringResource(R.string.not_saved_line), Mood.SHRUG) {
                if (page.hasProblem) Secondary(stringResource(R.string.error_open), onClick = actions::openProblem)
                Primary(stringResource(R.string.back_to_darkroom), onClick = actions::moveOn)
            }
            else Scene(Pink, Color(0xFFFF8FB2), stringResource(R.string.saving_title), stringResource(R.string.saving_line), Mood.IDLE) { Note(stringResource(R.string.saving_note), Ink) }
        Page.Kept -> Scene(Pink, Color(0xFFFF8FB2), stringResource(R.string.saved_title), stringResource(R.string.thrilled), Mood.PLEASED) { Primary(stringResource(R.string.back_to_darkroom), onClick = actions::moveOn) }
        is Page.Binned -> Scene(Coral, Color(0xFFFF6F58), stringResource(R.string.binned_title), stringResource(R.string.binned_line), Mood.SHRUG) {
            Secondary(stringResource(R.string.put_back)) { actions.putBack(page.id) }
            Primary(stringResource(R.string.back_to_darkroom), onClick = actions::moveOn)
        }
        Page.Fetching -> Scene(Yellow, Color(0xFFF5A81C), stringResource(R.string.fetching_title), stringResource(R.string.fetching_line), Mood.WORKING) {}
        Page.Developing -> Scene(Yellow, Color(0xFFF5A81C), stringResource(R.string.developing_title), stringResource(R.string.developing_line), Mood.WORKING) {}
        Page.Unreadable -> Scene(Coral, Color(0xFFFF6F58), stringResource(R.string.unreadable_title), stringResource(R.string.unreadable_line), Mood.SHRUG) {
            Primary(stringResource(R.string.back_to_darkroom), onClick = actions::moveOn)
        }
        is Page.Bin -> BinPage(page, actions)
        is Page.Question -> QuestionPage(page, actions)
        is Page.HowFar -> HowFarPage(page, actions)
        Page.MayHeKnow, is Page.People, is Page.Who, is Page.WhichOne, is Page.Met, is Page.Someone, is Page.Forget -> PeoplePages(page, actions)
        Page.Log, Page.Licences, is Page.Statistics, is Page.Problem -> Unit   // drawn by their own screens
    }
}

// The pages

@Composable
private fun AccessPage(page: Page.Access, actions: Actions) = Scene(
    Yellow, Color(0xFFF5A81C), stringResource(R.string.access_title),
    stringResource(R.string.access_line),
    Mood.IDLE, corner = { Corner(0, Ink, actions) },
) { Primary(if (page.wasRefused) stringResource(R.string.access_settings) else stringResource(R.string.access_allow), text = Yellow, onClick = actions::askForAccess) }

@Composable
private fun WorkingPage(page: Page.Working, actions: Actions) {
    val rocking = rememberInfiniteTransition(label = "tray")
    val tilt by rocking.animateFloat(-1.8f, 1.8f, infiniteRepeatable(tween(900, easing = FastOutSlowInEasing), RepeatMode.Reverse), label = "tilt")
    // The text decides how much room is left for Dodge.
    var textEnds by remember { mutableFloatStateOf(0f) }
    val density = LocalDensity.current
    Box(Modifier.fillMaxSize().background(Color(0xFF82191F))) {
        // Everything in the room is lit by the red lamp.
        BoxWithConstraints(
            Modifier.fillMaxSize().graphicsLayer(compositingStrategy = CompositingStrategy.Offscreen).drawWithContent {
                drawContent()
                drawRect(Color(0xFFF0383F), blendMode = BlendMode.Multiply)
            }.background(Color(0xFF8A4A48)),
        ) {
            val table = maxHeight * 0.71f
            val unit = minOf(maxWidth / 390, maxHeight / 844, (table - with(density) { textEnds.toDp() }) / 285).coerceAtLeast(0.3.dp)
            Canvas(Modifier.fillMaxSize()) {
                val top = table.toPx() - 350 * unit.toPx()
                val cone = Path().apply {
                    moveTo(size.width * 0.38f, top); lineTo(size.width * 0.62f, top)
                    lineTo(size.width, table.toPx()); lineTo(0f, table.toPx()); close()
                }
                drawPath(cone, Color(0xFFB05A52))
            }
            Dodge(Mood.WORKING, Modifier.width(unit * 236).align(Alignment.TopCenter).offset(y = table - unit * 280))
            Box(Modifier.fillMaxWidth().height(maxHeight - table).align(Alignment.BottomCenter).background(Color(0xFF6E3A40)))
            Box(Modifier.fillMaxWidth().height(5.dp).offset(y = table).background(Ink))
            Box(
                Modifier.align(Alignment.TopCenter).offset(y = table - unit * 34).size(unit * 260, unit * 116).rotate(tilt)
                    .background(Cream, Rounded).border(5.dp, Ink, Rounded).padding(10.dp).background(Color(0xFFD9A79B), RoundedCornerShape(8.dp)),
                contentAlignment = Alignment.Center,
            ) { Box(Modifier.size(unit * 126, unit * 76).background(Color.White).padding(5.dp).background(Color(0xFFE9D9D0))) }
        }
        Column(Modifier.fillMaxSize().safeDrawingPadding()) {
            Corner(page.inBin, SafeLight, actions)
            Box(Modifier.onGloballyPositioned { textEnds = it.positionInRoot().y + it.size.height }) {
                Heading(stringResource(R.string.working_title), stringResource(R.string.working_line), SafeLight)
            }
            Spacer(Modifier.weight(1f))
            Note(stringResource(R.string.working_note), SafeLight)
            Spacer(Modifier.height(28.dp))
        }
    }
}

@Composable
private fun ReadyPage(page: Page.Ready, actions: Actions) = Ground(Yellow, Color(0xFFF5A81C), { Corner(page.inBin, Ink, actions) }) {
    Heading(page.words.title, page.words.line, Ink)
    // The photos open the find too. Only for fingers, as a screen reader has the button.
    val opens = Modifier.pointerInput(actions) { detectTapGestures { actions.look() } }
    BoxWithConstraints(Modifier.weight(1f).fillMaxWidth().padding(top = 28.dp)) {
        if (page.pictures.size == 1) {
            val picture = page.pictures.single()
            val shape = (picture.width.toFloat() / picture.height).coerceIn(0.6f, 1.8f)
            val width = minOf(maxWidth * 0.74f, (maxHeight * 0.66f - 46.dp) * shape + 24.dp)
            Canvas(Modifier.fillMaxWidth().height(24.dp)) {
                drawPath(Path().apply { moveTo(0f, 0f); quadraticTo(size.width / 2, size.height * 1.4f, size.width, 0f) }, Ink, style = Stroke(4.dp.toPx()))
            }
            Print(picture, shape, Modifier.padding(start = 28.dp, top = 14.dp).width(width).rotate(-3f).then(opens))
            Dodge(Mood.READY, Modifier.align(Alignment.BottomEnd).padding(end = 20.dp).width(minOf(178.dp, maxHeight * 0.36f)))
        } else {
            val frames = frameHeight(page.pictures.map { it.width.toFloat() / it.height }, maxWidth - FilmEdge * 2, maxHeight * 0.5f - FilmHoles)
            Film(page.pictures, frames, Modifier.padding(top = 8.dp).testTag("film").then(opens))
            // He is a quarter taller than he is wide, and stands clear of the film.
            Dodge(Mood.IDLE, Modifier.align(Alignment.BottomCenter).width(minOf(250.dp, maxHeight * 0.5f, (maxHeight - frames - FilmHoles - 16.dp) * 0.8f)), look = -4f, film = false)
        }
    }
    Buttons { Primary(stringResource(R.string.look), text = Yellow, onClick = actions::look) }
}

/** The next few finds hang on a line and slowly clear up. The next one comes first and is the clearest. */
@Composable
private fun DryingPage(page: Page.Drying, actions: Actions) = Ground(Mint, Color(0xFF6FC4BA), { Corner(page.inBin, Ink, actions) }) {
    val line = when (page.mood) {
        DarkroomTime.Mood.ORDINARY -> R.string.drying_line
        DarkroomTime.Mood.LAZY -> R.string.drying_lazy
        DarkroomTime.Mood.GOOD -> R.string.drying_good
        DarkroomTime.Mood.FILM -> R.string.drying_film
    }
    Heading(stringResource(R.string.drying_title), stringResource(line), Ink)
    BoxWithConstraints(Modifier.weight(1f).fillMaxWidth().padding(top = 28.dp, bottom = 12.dp)) {
        val print = minOf(124.dp, (maxWidth - 80.dp) / 3, maxHeight * 0.4f)
        if (page.line.isNotEmpty()) {
            Canvas(Modifier.fillMaxWidth().height(22.dp)) {
                drawPath(Path().apply { moveTo(0f, 0f); quadraticTo(size.width / 2, size.height * 2, size.width, 0f) }, Ink, style = Stroke(4.dp.toPx()))
            }
        }
        Row(Modifier.fillMaxWidth().padding(top = 12.dp), Arrangement.spacedBy(16.dp, Alignment.CenterHorizontally)) {
            page.line.forEachIndexed { place, hanging ->
                // The line hangs lowest in the middle.
                val sag = if (page.line.size == 3 && place != 1) 0.dp else 6.dp
                DryingPrint(hanging, Modifier.padding(top = sag).width(print).rotate(listOf(-3f, 2f, -2f)[place % 3]))
            }
        }
        val room = maxHeight - (if (page.line.isEmpty()) 0.dp else print + 52.dp)
        Dodge(Mood.ASLEEP, Modifier.align(Alignment.BottomCenter).width(minOf(250.dp, room * 0.8f, maxWidth * 0.8f).coerceAtLeast(60.dp)))
    }
}

/** A print that isn't ready to be looked at. */
@Composable
private fun DryingPrint(hanging: Page.Drying.Hanging, modifier: Modifier) = Box(modifier) {
    // Most of it comes at the end, so the find isn't given away.
    val murk = (1 - hanging.clarity * hanging.clarity).toFloat()
    BoxWithConstraints(Modifier.background(Color.White).border(4.dp, Ink).padding(start = 7.dp, top = 7.dp, end = 7.dp, bottom = 20.dp).fillMaxWidth().aspectRatio(1f).clipToBounds().background(Ink)) {
        Image(hanging.picture, null, Modifier.fillMaxSize().blur(maxWidth * 0.16f * murk), contentScale = ContentScale.Crop)
        Box(Modifier.fillMaxSize().background(Ink.copy(alpha = 0.9f * murk)))
    }
    Box(Modifier.align(Alignment.TopCenter).offset(y = (-12).dp).size(12.dp, 28.dp).background(Orange, RoundedCornerShape(4.dp)).border(3.dp, Ink, RoundedCornerShape(4.dp)))
}

@Composable
private fun LookPage(page: Page.Look, actions: Actions) {
    val position = remember(page.review.current) { mutableFloatStateOf(0f) }
    var isLarge by rememberSaveable(page.review.current) { mutableStateOf(false) }
    if (isLarge && page.before != null && page.after != null) {
        CloseUpPage(page.review.current, page.before, page.after, actions) { isLarge = false }
    } else {
        SideBySide(page, position, actions) { isLarge = true }
    }
}

@Composable
private fun SideBySide(page: Page.Look, at: MutableFloatState, actions: Actions, onOpen: () -> Unit) = Box(Modifier.fillMaxSize().background(Blue)) {
    var position by at
    Column(Modifier.fillMaxSize().safeDrawingPadding()) {
        Row(Modifier.fillMaxWidth().padding(end = 20.dp), verticalAlignment = Alignment.Bottom) {
            Column(Modifier.weight(1f)) {
                BackArrow(Color.White, actions::back)
                Title(
                    if (page.isSeries) stringResource(R.string.one_of, page.review.photos.indexOf(page.review.current) + 1, page.review.photos.size) else stringResource(R.string.before_and_after),
                    Color.White, 34.sp, Modifier.padding(start = 24.dp, bottom = 16.dp),
                )
            }
            Dodge(Mood.IDLE, Modifier.width(104.dp), look = (position - 0.5f) * 14, film = !page.isSeries)
        }
        BoxWithConstraints(Modifier.weight(1f).fillMaxWidth().padding(horizontal = 20.dp), contentAlignment = Alignment.Center) {
            val after = page.after
            val shape = if (after == null) 0.8f else after.width.toFloat() / after.height
            val width = minOf(maxWidth, maxHeight * shape)
            Box(Modifier.size(width, width / shape).background(Ink, RoundedCornerShape(18.dp)).padding(4.dp).clip(RoundedCornerShape(14.dp))) {
                if (after != null && page.before != null) Compare(page.before, after, position, onOpen = onOpen) { position = it }
            }
        }
        Spacer(Modifier.height(14.dp))
        if (page.isSeries) Strip(page, actions)
        Row(Modifier.fillMaxWidth().padding(horizontal = 24.dp), Arrangement.spacedBy(12.dp)) {
            Push(stringResource(R.string.bin_it), Color.White, Ink, Modifier.weight(1f), actions::bin)
            Push(stringResource(R.string.keep_it), Yellow, Ink, Modifier.weight(1f), actions::keep)
        }
        if (page.isSeries) {
            Box(Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable(role = Role.Button, onClick = actions::keepRest), Alignment.Center) {
                Text(if (page.review.verdicts.isEmpty()) stringResource(R.string.keep_all, inWords(page.review.photos.size)) else stringResource(R.string.keep_rest), color = Color.White, style = body(17.sp, FontWeight.Bold))
            }
            NamesInPhoto(page, actions)
            if (page.review.kept.any { page.copies[it] == Copy.FAILED }) Note(stringResource(R.string.not_all_saved), Color.White)
        } else {
            NamesInPhoto(page, actions)
            Note(stringResource(R.string.original_stays), Color.White)
            Spacer(Modifier.height(16.dp))
        }
    }
}

/** Everyone he knows in the photo, each with a button to say that it isn't them. It can be undone for as long as the photo is there. Then those he would like to know. */
@Composable
private fun NamesInPhoto(page: Page.Look, actions: Actions) {
    if (page.named.isEmpty() && page.strangers.isEmpty()) return
    LazyRow(Modifier.fillMaxWidth().padding(top = 10.dp), contentPadding = PaddingValues(horizontal = 24.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        items(page.named, key = { it.face }) { one ->
            val text = stringResource(if (one.isCorrected) R.string.look_not_undo else R.string.someone_not, one.name)
            FaceButton(one.picture, text, if (one.isCorrected) Yellow else Color.White) { actions.correct(one.face, one.id) }
        }
        items(page.strangers, key = { it.face }) { one ->
            val text = one.likely?.let { stringResource(R.string.look_is_it, it) } ?: stringResource(R.string.who_title)
            FaceButton(one.picture, text, Yellow) { actions.askAbout(one.face) }
        }
    }
}

/** With the face, because two in a photo can have been given the same name. */
@Composable
private fun FaceButton(picture: ImageBitmap?, text: String, fill: Color, onClick: () -> Unit) = Row(
    Modifier.heightIn(min = 48.dp).clip(CircleShape).background(fill).clickable(role = Role.Button, onClick = onClick).padding(start = 6.dp, end = 14.dp),
    Arrangement.spacedBy(8.dp), Alignment.CenterVertically,
) {
    Portrait(picture, 36.dp, edge = 2.dp)
    Text(text, color = Ink, style = body(16.sp), maxLines = 1)
}

@Composable
private fun DonePage(page: Page.Done, actions: Actions) {
    val kept = page.review.kept.size
    val binned = page.review.binned.size
    val (title, line) = when {
        binned == 0 -> stringResource(R.string.done_kept_all, inWords(kept)) to stringResource(R.string.thrilled)
        kept == 0 -> stringResource(R.string.binned_title) to stringResource(R.string.done_binned_all, inWords(binned))
        else -> stringResource(R.string.done_some, inWords(kept), inWords(binned)) to stringResource(R.string.done_some_line)
    }
    val colours = if (kept > 0) Pink to Color(0xFFFF8FB2) else Coral to Color(0xFFFF6F58)
    Scene(colours.first, colours.second, title, line, if (kept > 0) Mood.PLEASED else Mood.SHRUG) {
        if (binned > 0) Secondary(stringResource(R.string.put_one_back), actions::putOneBack)
        Primary(stringResource(R.string.back_to_darkroom), onClick = actions::moveOn)
    }
}

@Composable
private fun BinPage(page: Page.Bin, actions: Actions) = Column(Modifier.fillMaxSize().background(Coral).safeDrawingPadding()) {
    BackArrow(Ink, actions::back)
    Heading(stringResource(R.string.bin_title), stringResource(R.string.bin_line), Ink)
    LazyColumn(Modifier.weight(1f).padding(top = 20.dp)) {
        items(page.items, key = { it.id }) { item ->
            Row(Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 8.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                Box(Modifier.size(72.dp).background(Color.White).border(3.dp, Ink).padding(6.dp)) {
                    item.picture?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) }
                }
                if (LocalDensity.current.fontScale > 1.15f) Column(Modifier.weight(1f), Arrangement.spacedBy(8.dp)) {
                    Text(item.words, color = Ink, style = body(16.sp))
                    Push(stringResource(R.string.put_back), Color.White, Ink) { actions.putBack(item.id) }
                } else {
                    Text(item.words, Modifier.weight(1f), Ink, style = body(16.sp))
                    Push(stringResource(R.string.put_back), Color.White, Ink) { actions.putBack(item.id) }
                }
            }
        }
    }
}

/**
 * What a yes means is all in the text, so it scrolls if it has to. The policy and the answers are always in view.
 * They look the same on purpose.
 */
@Composable
private fun QuestionPage(page: Page.Question, actions: Actions) = Ground(Mint, Color(0xFF6FC4BA)) {
    val (title, line, more) = when (page.setting) {
        Setting.PEOPLE -> Triple(R.string.people_ask, R.string.people_ask_line, R.string.people_never)
        Setting.MOMENT -> Triple(R.string.moment_ask, R.string.moment_ask_line, R.string.ask_change)
        Setting.STATISTICS -> Triple(R.string.statistics_title, R.string.statistics_what, R.string.statistics_never)
    }
    val (no, yes) = when (page.setting) {
        Setting.PEOPLE -> R.string.people_no to R.string.people_yes
        Setting.MOMENT -> R.string.moment_no to R.string.moment_yes
        Setting.STATISTICS -> R.string.statistics_no to R.string.statistics_yes
    }
    // A second tap on the question before must not answer this one.
    var isReady by remember(page.setting) { mutableStateOf(false) }
    LaunchedEffect(page.setting) { delay(500); isReady = true }
    fun answer(yes: Boolean) { if (isReady) actions.answer(page.setting, yes) }

    Column(Modifier.weight(1f).verticalScroll(remember(page.setting) { ScrollState(0) })) {
        if (page.count > 1) Text(stringResource(R.string.who_count, page.number, page.count), Modifier.padding(horizontal = 24.dp), Ink, style = body(16.sp))
        Heading(stringResource(title), stringResource(line), Ink)
        Text(stringResource(more), Modifier.padding(horizontal = 24.dp, vertical = 16.dp), Ink, style = body(18.sp))
        Dodge(Mood.IDLE, Modifier.width(120.dp).align(Alignment.CenterHorizontally))
    }
    if (page.setting == Setting.STATISTICS) Box(Modifier.padding(horizontal = 10.dp)) { Quiet(stringResource(R.string.policy), Ink, policy()) }
    Buttons {
        Secondary(stringResource(no)) { answer(false) }
        Secondary(stringResource(yes)) { answer(true) }
    }
}

/** The three steps, each going further than the one before. The last one can be seen, but not chosen. */
@Composable
private fun HowFarPage(page: Page.HowFar, actions: Actions) = Ground(Yellow, Color(0xFFFF8FB2), { BackArrow(Ink, actions::back) }) {
    Column(Modifier.weight(1f).verticalScroll(rememberScrollState())) {
        Heading(stringResource(R.string.far_title), stringResource(R.string.far_line), Ink)
        Column(Modifier.padding(horizontal = 24.dp, vertical = 20.dp).selectableGroup(), Arrangement.spacedBy(12.dp)) {
            for (step in Freedom.entries) Step(step, step == page.chosen) { actions.choose(step) }
        }
        Dodge(Mood.SHRUG, Modifier.padding(end = 24.dp, bottom = 16.dp).width(110.dp).align(Alignment.End))
    }
}

@Composable
private fun Step(step: Freedom, isChosen: Boolean, onChoose: () -> Unit) {
    val (name, line) = when (step) {
        Freedom.CLASSIC -> R.string.far_classic to R.string.far_classic_line
        Freedom.STEADY -> R.string.far_steady to R.string.far_steady_line
        Freedom.WILD -> R.string.far_wild to R.string.far_wild_line
    }
    val frame = if (step.isReady) {
        Modifier.clip(Rounded).background(Color.White).border(3.dp, Ink, Rounded).selectable(isChosen, role = Role.RadioButton, onClick = onChoose)
    } else {
        // Filled, so the edge of the floor doesn't show through.
        Modifier.semantics(mergeDescendants = true) {}.background(Yellow, Rounded).drawBehind {
            val line = 3.dp.toPx()
            drawRoundRect(
                Ink, Offset(line / 2, line / 2), Size(size.width - line, size.height - line), CornerRadius(16.dp.toPx() - line / 2),
                Stroke(line, pathEffect = PathEffect.dashPathEffect(floatArrayOf(8.dp.toPx(), 6.dp.toPx()))),
            )
        }
    }
    Row(Modifier.fillMaxWidth().then(frame).padding(16.dp), Arrangement.spacedBy(14.dp)) {
        Canvas(Modifier.size(26.dp)) {
            if (!step.isReady) return@Canvas
            drawCircle(Ink, 11.5.dp.toPx(), style = Stroke(3.dp.toPx()))
            if (isChosen) drawCircle(Ink, 6.dp.toPx())
        }
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
            Text(stringResource(name), color = Ink, style = body(18.sp, FontWeight.Bold))
            Text(stringResource(line), color = Ink, style = body(16.sp))
            if (!step.isReady) Text(stringResource(R.string.far_not_yet), color = Ink, style = body(16.sp, FontWeight.Bold))
        }
    }
}

// The parts

/** A page with a few words, Dodge in one of his moods, and a button or two. */
@Composable
internal fun Scene(
    ground: Color, floor: Color, title: String, line: String, mood: Mood,
    corner: @Composable () -> Unit = { Spacer(Modifier.height(48.dp)) },
    buttons: @Composable ColumnScope.() -> Unit,
) {
    var feet by remember { mutableFloatStateOf(Float.POSITIVE_INFINITY) }
    Ground(ground, floor, corner, feet) {
        Heading(title, line, Ink)
        BoxWithConstraints(Modifier.weight(1f).fillMaxWidth().padding(vertical = 12.dp).onGloballyPositioned { feet = it.positionInRoot().y + it.size.height }, Alignment.BottomCenter) {
            Dodge(mood, Modifier.width(minOf(290.dp, maxHeight * 0.8f, maxWidth * 0.8f)))
        }
        Buttons(buttons)
    }
}

/** The floor goes a little further up than the [feet], in pixels from the top, when the buttons below them take a lot of room. */
@Composable
internal fun Ground(
    ground: Color, floor: Color, corner: @Composable () -> Unit = { Spacer(Modifier.height(48.dp)) },
    feet: Float = Float.POSITIVE_INFINITY, content: @Composable ColumnScope.() -> Unit,
) =
    Box(Modifier.fillMaxSize().background(ground)) {
        Canvas(Modifier.fillMaxSize()) {
            val top = minOf(size.height * 0.73f, feet - 28.dp.toPx())
            drawRect(floor, Offset(0f, top), Size(size.width, size.height - top))
        }
        Column(Modifier.fillMaxSize().safeDrawingPadding()) {
            corner()
            content()
        }
    }

/** The quiet way to the log and the bin. */
@Composable
private fun Corner(inBin: Int, colour: Color, actions: Actions) = Row(Modifier.fillMaxWidth().height(48.dp).padding(horizontal = 12.dp), Arrangement.End) {
    if (inBin > 0) Quiet(stringResource(R.string.open_bin), colour, actions::openBin)
    Quiet(stringResource(R.string.open_log), colour, actions::openLog)
}

@Composable
internal fun Quiet(text: String, colour: Color, onClick: () -> Unit) =
    Box(Modifier.height(48.dp).clickable(role = Role.Button, onClick = onClick).padding(horizontal = 14.dp), Alignment.Center) {
        Text(text, color = colour, style = body(16.sp, FontWeight.Bold))
    }

@Composable
internal fun Heading(title: String, line: String, colour: Color) = Column(Modifier.padding(horizontal = 24.dp)) {
    Title(title, colour, 42.sp)
    if (line.isNotEmpty()) Text(line, Modifier.padding(top = 12.dp), colour, style = body(18.sp).copy(lineBreak = LineBreak.Heading))
}

@Composable
internal fun Title(text: String, colour: Color, size: TextUnit, modifier: Modifier = Modifier) = Text(
    text, modifier.semantics { heading() }, colour,
    style = TextStyle(fontFamily = Loud, fontSize = size, lineHeight = size * 1.05f, lineBreak = LineBreak.Heading),
)

@Composable
internal fun Note(text: String, colour: Color) =
    Text(text, Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 12.dp), colour, textAlign = TextAlign.Center, style = body(16.sp))

internal fun body(size: TextUnit, weight: FontWeight = FontWeight.Medium) =
    TextStyle(fontFamily = Plain, fontWeight = weight, fontSize = size, lineHeight = size * 1.4f)

@Composable
internal fun Buttons(content: @Composable ColumnScope.() -> Unit) =
    Column(Modifier.fillMaxWidth().padding(start = 24.dp, end = 24.dp, bottom = 24.dp), Arrangement.spacedBy(12.dp), content = content)

@Composable internal fun Primary(label: String, text: Color = Color.White, onClick: () -> Unit) = Push(label, Ink, text, Modifier.fillMaxWidth(), onClick)
@Composable internal fun Secondary(label: String, onClick: () -> Unit) = Push(label, Color.White, Ink, Modifier.fillMaxWidth(), onClick)

@Composable
internal fun Push(label: String, fill: Color, text: Color, modifier: Modifier = Modifier, onClick: () -> Unit) = Box(
    modifier.heightIn(min = 56.dp).clip(Rounded).background(fill).border(3.dp, Ink, Rounded).clickable(role = Role.Button, onClick = onClick)
        .padding(horizontal = 16.dp, vertical = 8.dp),
    Alignment.Center,
) { Text(label, color = text, textAlign = TextAlign.Center, style = body(18.sp, FontWeight.Bold)) }

@Composable
internal fun BackArrow(colour: Color, onClick: () -> Unit) {
    val name = stringResource(R.string.back)
    Box(Modifier.padding(start = 12.dp).size(48.dp).clickable(role = Role.Button, onClick = onClick).semantics { contentDescription = name }, Alignment.Center) {
        Canvas(Modifier.size(26.dp)) {
            val arrow = Path().apply {
                moveTo(size.width * 0.85f, size.height / 2); lineTo(size.width * 0.15f, size.height / 2)
                moveTo(size.width * 0.45f, size.height * 0.2f); lineTo(size.width * 0.15f, size.height / 2); lineTo(size.width * 0.45f, size.height * 0.8f)
            }
            drawPath(arrow, colour, style = Stroke(2.6.dp.toPx(), cap = StrokeCap.Round))
        }
    }
}

/** A print on the line, held by two pegs. */
@Composable
private fun Print(picture: ImageBitmap, shape: Float, modifier: Modifier) = BoxWithConstraints(modifier) {
    val fromEdge = minOf(32.dp, maxWidth * 0.15f)
    Box(Modifier.background(Color.White).border(4.dp, Ink).padding(start = 12.dp, top = 12.dp, end = 12.dp, bottom = 34.dp)) {
        Image(picture, stringResource(R.string.developed_photo), Modifier.fillMaxWidth().aspectRatio(shape), contentScale = ContentScale.Crop)
    }
    for (side in listOf(Alignment.TopStart, Alignment.TopEnd)) {
        Box(Modifier.align(side).padding(horizontal = fromEdge).offset(y = (-14).dp).size(14.dp, 34.dp).background(Orange, RoundedCornerShape(4.dp)).border(3.dp, Ink, RoundedCornerShape(4.dp)))
    }
}

private val FilmEdge = 8.dp
private val FilmGap = 7.dp
/** The film above and below the photos, with the holes. */
private val FilmHoles = 44.dp

/**
 * Frames side by side, all the same height, each as wide as its photo needs. So nobody loses their head.
 * As high as is [offered], but at most 100, and low enough for all the photos to fit in the [width]. [shapes] are width divided by height.
 */
internal fun frameHeight(shapes: List<Float>, width: Dp, offered: Dp): Dp =
    minOf((width - FilmGap * (shapes.size - 1)).coerceAtLeast(0.dp) / shapes.sum().coerceAtLeast(0.1f), offered.coerceIn(40.dp, 100.dp))

/** Whole photos on a strip of film that runs off both edges. */
@Composable
private fun Film(pictures: List<ImageBitmap>, frames: Dp, modifier: Modifier = Modifier) = FilmBase(frames + FilmHoles, modifier) {
    Row(Modifier.fillMaxWidth().padding(horizontal = FilmEdge), Arrangement.spacedBy(FilmGap, Alignment.CenterHorizontally)) {
        for (picture in pictures) Image(picture, null, Modifier.size(frames * (picture.width.toFloat() / picture.height), frames).clip(RoundedCornerShape(5.dp)), contentScale = ContentScale.FillBounds)
    }
}

@Composable
private fun FilmBase(height: Dp, modifier: Modifier, content: @Composable BoxScope.() -> Unit) =
    Box(modifier.fillMaxWidth().height(height).background(Ink).padding(vertical = 4.dp).background(FilmBrown), Alignment.Center) {
        Canvas(Modifier.fillMaxSize()) {
            val hole = Size(9.dp.toPx(), 7.dp.toPx())
            var x = 4.dp.toPx()
            while (x < size.width) {
                drawRect(Cream, Offset(x, 5.dp.toPx()), hole)
                drawRect(Cream, Offset(x, size.height - 5.dp.toPx() - hole.height), hole)
                x += 19.dp.toPx()
            }
        }
        content()
    }

/** A short series fills the width. A long one runs off the edge, and follows the photo being looked at. */
@Composable
private fun Strip(page: Page.Look, actions: Actions) = FilmBase(104.dp, Modifier.padding(bottom = 14.dp)) {
    val photos = page.review.photos
    if (photos.size <= 7) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 12.dp), Arrangement.spacedBy(7.dp)) {
            photos.forEachIndexed { i, photo -> Frame(page, i, photo, Modifier.weight(1f), actions) }
        }
    } else {
        val state = rememberLazyListState()
        LaunchedEffect(page.review.current) { state.animateScrollToItem((photos.indexOf(page.review.current) - 2).coerceAtLeast(0)) }
        LazyRow(Modifier.fillMaxWidth(), state, PaddingValues(horizontal = 12.dp), horizontalArrangement = Arrangement.spacedBy(7.dp)) {
            itemsIndexed(photos) { i, photo -> Frame(page, i, photo, Modifier.width(48.dp), actions) }
        }
    }
}

@Composable
private fun Frame(page: Page.Look, index: Int, photo: String, modifier: Modifier, actions: Actions) {
    val verdict = page.review.verdicts[photo]
    val sign = when (verdict) {
        null -> null
        false -> Sign.BINNED
        // The check mark only shows once the copy is in the photo library.
        true -> when (page.copies[photo]) { Copy.SAVED -> Sign.SAVED; Copy.FAILED -> Sign.NOT_SAVED; else -> Sign.SAVING }
    }
    val said = stringResource(sign?.said ?: R.string.photo_number, index + 1)
    Box(
        modifier.height(58.dp).clip(RoundedCornerShape(6.dp)).background(Ink)
            .then(if (photo == page.review.current) Modifier.border(4.dp, Yellow, RoundedCornerShape(6.dp)) else Modifier)
            .clickable(role = Role.Button) { actions.pick(photo) }.semantics { contentDescription = said },
    ) {
        page.strip[photo]?.let { Image(it, null, Modifier.fillMaxSize().padding(4.dp).alpha(if (verdict == false) 0.35f else 1f), contentScale = ContentScale.Crop) }
        if (sign != null) Mark(sign, Modifier.align(Alignment.BottomEnd).padding(3.dp))
    }
}

private enum class Sign(val said: Int) {
    SAVED(R.string.photo_kept), SAVING(R.string.photo_saving), NOT_SAVED(R.string.photo_not_saved), BINNED(R.string.photo_binned)
}

@Composable
private fun Mark(sign: Sign, modifier: Modifier) = Canvas(modifier.size(22.dp).background(if (sign == Sign.BINNED) Color.White else Yellow, CircleShape).border(2.dp, Ink, CircleShape)) {
    val w = size.width
    val lines = Path().apply {
        when (sign) {
            Sign.SAVED -> { moveTo(w * 0.28f, w * 0.5f); lineTo(w * 0.45f, w * 0.68f); lineTo(w * 0.72f, w * 0.34f) }
            Sign.BINNED -> { moveTo(w * 0.33f, w * 0.33f); lineTo(w * 0.67f, w * 0.67f); moveTo(w * 0.67f, w * 0.33f); lineTo(w * 0.33f, w * 0.67f) }
            Sign.NOT_SAVED -> { moveTo(w * 0.5f, w * 0.24f); lineTo(w * 0.5f, w * 0.56f) }
            Sign.SAVING -> {}
        }
    }
    drawPath(lines, Ink, style = Stroke(3.dp.toPx()))
    if (sign == Sign.NOT_SAVED) drawCircle(Ink, w * 0.07f, Offset(w * 0.5f, w * 0.72f))
    if (sign == Sign.SAVING) for (x in listOf(0.28f, 0.5f, 0.72f)) drawCircle(Ink, w * 0.07f, Offset(w * x, w * 0.5f))
}

/** Before on the left of the handle, after on the right. It opens on after. A tap opens the photo on the whole screen. */
@Composable
private fun Compare(before: ImageBitmap, after: ImageBitmap, position: Float, name: String = stringResource(R.string.compare), open: String = stringResource(R.string.full_screen), onOpen: () -> Unit, onMove: (Float) -> Unit) = BoxWithConstraints(
    Modifier.fillMaxSize()
        .pointerInput(Unit) { detectTapGestures { onOpen() } }
        .pointerInput(Unit) { detectHorizontalDragGestures { change, _ -> change.consume(); onMove((change.position.x / size.width).coerceIn(0f, 1f)) } }
        .semantics {
            contentDescription = name
            progressBarRangeInfo = ProgressBarRangeInfo(position, 0f..1f)
            setProgress { onMove(it.coerceIn(0f, 1f)); true }
            onClick(open) { onOpen(); true }
        },
) {
    Image(after, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
    Image(before, null, Modifier.fillMaxSize().drawWithContent { clipRect(right = size.width * position) { this@drawWithContent.drawContent() } }, contentScale = ContentScale.Crop)
    Box(Modifier.offset(x = maxWidth * position - 2.dp).width(4.dp).fillMaxHeight().background(Color.White))
    // Stays inside the photo at either end, so it can be seen that there is something to drag.
    Canvas(Modifier.align(Alignment.CenterStart).offset(x = (maxWidth * position - 24.dp).coerceAtMost(maxWidth - 54.dp).coerceAtLeast(6.dp)).size(48.dp).background(Yellow, CircleShape).border(4.dp, Ink, CircleShape)) {
        val w = size.width
        val arrows = Path().apply {
            moveTo(w * 0.4f, w * 0.36f); lineTo(w * 0.26f, w * 0.5f); lineTo(w * 0.4f, w * 0.64f)
            moveTo(w * 0.6f, w * 0.36f); lineTo(w * 0.74f, w * 0.5f); lineTo(w * 0.6f, w * 0.64f)
        }
        drawPath(arrows, Ink, style = Stroke(3.dp.toPx(), cap = StrokeCap.Round))
    }
    if (maxWidth >= 220.dp) {
        if (position > 0.25f) Tag(stringResource(R.string.before), Ink, Color.White, Modifier.align(Alignment.TopStart))
        if (position < 0.75f) Tag(stringResource(R.string.after), Color.White, Ink, Modifier.align(Alignment.TopEnd))
    }
}

@Composable
private fun Tag(text: String, fill: Color, colour: Color, modifier: Modifier) =
    Text(text, modifier.padding(10.dp).background(fill, RoundedCornerShape(8.dp)).padding(horizontal = 10.dp, vertical = 3.dp), colour, style = body(14.sp, FontWeight.Bold))

/** For the middle of a sentence. */
@Composable
private fun inWords(n: Int) = Caption.number(n, languageOf(stringResource(R.string.language))).lowercase()
