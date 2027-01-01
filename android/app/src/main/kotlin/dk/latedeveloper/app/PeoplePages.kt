package dk.latedeveloper.app

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import dk.latedeveloper.darkroom.Place

private val Sky = Color(0xFFC9D6FF)
private const val LONGEST_NAME = 40

/** The people and animals he knows, and what he asks about them. */
@Composable
internal fun PeoplePages(page: Page, actions: Actions) {
    when (page) {
        Page.MayHeKnow -> MayHeKnowPage(actions)
        is Page.People -> ListPage(page, actions)
        is Page.Who -> WhoPage(page, actions)
        is Page.WhichOne -> WhichOnePage(page, actions)
        is Page.Met -> MetPage(page, actions)
        is Page.Someone -> SomeonePage(page, actions)
        is Page.Forget -> Scene(
            Coral, Color(0xFFFF6F58),
            page.name?.let { stringResource(R.string.forget_title, it) } ?: stringResource(R.string.forget_all_title),
            stringResource(if (page.name != null) R.string.forget_line else R.string.forget_all_line), Mood.SHRUG,
        ) {
            Secondary(stringResource(R.string.forget_no), actions::back)
            Primary(stringResource(R.string.forget_yes), onClick = actions::forget)
        }
        else -> Unit
    }
}

/** Yes and no look the same on purpose. */
@Composable
private fun MayHeKnowPage(actions: Actions) = Ground(Mint, Color(0xFF6FC4BA), { BackArrow(Ink, actions::back) }) {
    Column(Modifier.weight(1f).verticalScroll(rememberScrollState())) {
        Heading(stringResource(R.string.people_ask), stringResource(R.string.people_ask_line), Ink)
        Text(stringResource(R.string.people_never), Modifier.padding(horizontal = 24.dp, vertical = 16.dp), Ink, style = body(18.sp))
        Dodge(Mood.IDLE, Modifier.width(120.dp).align(Alignment.CenterHorizontally))
    }
    Buttons {
        Secondary(stringResource(R.string.people_no), actions::declinePeople)
        Secondary(stringResource(R.string.people_yes), actions::meetPeople)
    }
}

@Composable
private fun ListPage(page: Page.People, actions: Actions) = Ground(Mint, Mint, { BackArrow(Ink, actions::back) }) {
    if (page.known.isEmpty()) Heading(stringResource(R.string.people_none_title), stringResource(R.string.people_none_line), Ink)
    else Heading(stringResource(R.string.people_title), stringResource(R.string.people_line), Ink)
    Everyone(page.known, Modifier.weight(1f)) { actions.openSomeone(it) }
    Buttons {
        if (page.canAsk) Primary(stringResource(R.string.who_title), onClick = actions::ask)
        Secondary(stringResource(R.string.forget_all)) { actions.openForget(null) }
    }
}

/** Not the same words each time. */
private fun hint(hint: Place.Who.Hint, page: Page.Who): Int = when (hint) {
    Place.Who.Hint.SEVERAL -> R.string.who_hint_several
    Place.Who.Hint.LAST -> R.string.who_hint_last
    Place.Who.Hint.ONE -> if (page.animals != null) R.string.who_hint_animal else if (page.number % 2 == 1) R.string.who_hint_one else R.string.who_hint_ready
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun WhoPage(page: Page.Who, actions: Actions) = Ground(Yellow, Yellow, { BackArrow(Ink, actions::back) }) {
    var name by rememberSaveable(page.group) { mutableStateOf("") }
    val likely = page.animals?.likely.orEmpty()
    var isSomeoneElse by rememberSaveable(page.group) { mutableStateOf(false) }
    Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState())) {
        val title = when (likely.size) {
            0 -> stringResource(R.string.who_title)
            1 -> stringResource(R.string.who_one, likely[0].name)
            2 -> stringResource(R.string.who_two, likely[0].name, likely[1].name)
            else -> stringResource(R.string.who_three, likely[0].name, likely[1].name, likely[2].name)
        }
        if (page.count > 1) Text(stringResource(R.string.who_count, page.number, page.count), Modifier.padding(horizontal = 24.dp), Ink, style = body(16.sp))
        page.hint?.let { Text(stringResource(hint(it, page)), Modifier.padding(horizontal = 24.dp), Ink, style = body(16.sp)) }
        Heading(title, if (page.animals != null) stringResource(R.string.who_alike) else pluralStringResource(R.plurals.who_line, page.photos, page.photos), Ink)
        if (page.animals != null) Alike(page.animals, actions::leaveOut)
        else Portrait(page.picture, 190.dp, Modifier.padding(vertical = 16.dp).align(Alignment.CenterHorizontally))
        Note(stringResource(R.string.who_note), Ink)
    }
    Buttons {
        if (likely.isNotEmpty() && !isSomeoneElse) {
            for (someone in likely) Primary(someone.name) { actions.join(someone.id) }
            Secondary(stringResource(R.string.who_else)) { isSomeoneElse = true }
        } else {
            NameField(name, { name = it }) { actions.name(name) }
            Primary(stringResource(R.string.who_save)) { actions.name(name) }
            // The keyboard takes the room, and someone who is typing has made up their mind.
            if (page.hasOthers && !WindowInsets.isImeVisible) Secondary(stringResource(R.string.who_known), actions::knowThem)
        }
        if (!WindowInsets.isImeVisible) Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) {
            Quiet(stringResource(R.string.not_now), Ink, actions::notNow)
            Quiet(stringResource(R.string.who_never), Ink, actions::neverAsk)
        }
    }
}

/** Animals that look the same to him. A tap leaves one out, and another takes it back. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Alike(animals: Page.Who.Animals, onTap: (String) -> Unit) = FlowRow(
    Modifier.fillMaxWidth().padding(horizontal = 24.dp, vertical = 16.dp), Arrangement.spacedBy(10.dp), Arrangement.spacedBy(10.dp),
) {
    animals.faces.entries.forEachIndexed { i, (id, picture) ->
        val label = stringResource(R.string.someone_face, i + 1)
        val isIn = id !in animals.leftOut
        Portrait(
            picture, 88.dp,
            Modifier.alpha(if (isIn) 1f else 0.3f).toggleable(isIn, role = Role.Checkbox) { onTap(id) }.semantics { contentDescription = label },
        )
    }
}

@Composable
private fun WhichOnePage(page: Page.WhichOne, actions: Actions) = Ground(Sky, Sky, { BackArrow(Ink, actions::back) }) {
    Portrait(page.picture, 92.dp, Modifier.align(Alignment.CenterHorizontally).padding(bottom = 8.dp))
    Heading(stringResource(R.string.which_title), "", Ink)
    Everyone(page.known, Modifier.weight(1f)) { actions.join(it) }
    Buttons { Secondary(stringResource(R.string.which_none), actions::back) }
}

@Composable
private fun MetPage(page: Page.Met, actions: Actions) = Ground(Pink, Color(0xFFFF8FB2)) {
    Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState())) {
        Heading(
            stringResource(if (page.isNew) R.string.met_new_title else R.string.met_title, page.name),
            stringResource(if (page.isNew) R.string.met_new_line else R.string.met_line), Ink,
        )
        Row(Modifier.padding(vertical = 20.dp).align(Alignment.CenterHorizontally)) { for (picture in page.pictures) Portrait(picture, 130.dp) }
        Dodge(Mood.PLEASED, Modifier.width(150.dp).align(Alignment.CenterHorizontally))
    }
    Buttons {
        Secondary(stringResource(R.string.met_undo), actions::undoMeeting)
        Primary(stringResource(if (page.hasMore) R.string.met_next else R.string.met_done), onClick = actions::goOn)
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun SomeonePage(page: Page.Someone, actions: Actions) = Ground(Mint, Mint, { BackArrow(Ink, actions::back) }) {
    val who = page.who
    var name by rememberSaveable(who.id, who.name) { mutableStateOf(who.name) }
    var chosen by remember(page.faces.keys) { mutableStateOf<String?>(null) }
    Column(Modifier.weight(1f).verticalScroll(rememberScrollState())) {
        Heading(who.name, pluralStringResource(R.plurals.people_photos, who.photos, who.photos), Ink)
        LazyRow(Modifier.padding(top = 20.dp), contentPadding = PaddingValues(horizontal = 24.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            itemsIndexed(page.faces.entries.toList(), key = { _, face -> face.key }) { i, (id, picture) ->
                val label = stringResource(R.string.someone_face, i + 1)
                Portrait(
                    picture, 96.dp,
                    Modifier.selectable(chosen == id, role = Role.RadioButton) { chosen = if (chosen == id) null else id }.semantics { contentDescription = label },
                    edge = if (chosen == id) 8.dp else 3.dp,
                )
            }
        }
        if (page.faces.isNotEmpty()) Note(stringResource(R.string.someone_faces, who.name), Ink)
    }
    Buttons {
        chosen?.let { face -> Primary(stringResource(R.string.someone_not, who.name)) { actions.notThem(face, who.id) } }
        NameField(name, { name = it }) { actions.rename(who.id, name) }
        if (name.isNotBlank() && name.trim() != who.name) Primary(stringResource(R.string.who_save)) { actions.rename(who.id, name) }
        if (!WindowInsets.isImeVisible) {
            Secondary(stringResource(if (who.isHidden) R.string.someone_show else R.string.someone_hide, who.name)) { actions.hide(who.id, !who.isHidden) }
            Box(Modifier.align(Alignment.CenterHorizontally)) { Quiet(stringResource(R.string.someone_forget, who.name), Ink) { actions.openForget(who.id) } }
        }
    }
}

// The parts

@Composable
private fun Everyone(known: List<Known>, modifier: Modifier, onChoose: (String) -> Unit) =
    LazyColumn(modifier, contentPadding = PaddingValues(horizontal = 24.dp, vertical = 20.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        items(known, key = { it.id }) { someone ->
            Row(
                Modifier.fillMaxWidth().clip(Rounded).background(Color.White).border(3.dp, Ink, Rounded)
                    .clickable(role = Role.Button) { onChoose(someone.id) }.padding(12.dp),
                Arrangement.spacedBy(14.dp), Alignment.CenterVertically,
            ) {
                Portrait(someone.picture, 52.dp)
                Column(Modifier.weight(1f)) {
                    Text(someone.name, color = Ink, style = body(18.sp, FontWeight.Bold))
                    val photos = pluralStringResource(R.plurals.people_photos, someone.photos, someone.photos)
                    Text(if (someone.isHidden) stringResource(R.string.people_hidden) else photos, color = Ink, style = body(16.sp))
                }
            }
        }
    }

@Composable
internal fun Portrait(picture: ImageBitmap?, size: Dp, modifier: Modifier = Modifier, edge: Dp = 3.dp) =
    Box(modifier.size(size).clip(CircleShape).background(Color.White).border(edge, Ink, CircleShape)) {
        picture?.let { Image(it, null, Modifier.fillMaxSize().padding(edge).clip(CircleShape), contentScale = ContentScale.Crop) }
    }

/** The keyboard doesn't correct a name, so it stays as it was typed. */
@Composable
private fun NameField(name: String, onChange: (String) -> Unit, onDone: () -> Unit) {
    val label = stringResource(R.string.who_name)
    BasicTextField(
        name, { onChange(it.take(LONGEST_NAME)) },
        Modifier.fillMaxWidth().semantics { contentDescription = label },
        textStyle = body(18.sp).copy(color = Ink), singleLine = true, cursorBrush = SolidColor(Ink),
        keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Words, autoCorrectEnabled = false, imeAction = ImeAction.Done),
        keyboardActions = KeyboardActions(onDone = { onDone() }),
        decorationBox = { field ->
            Box(Modifier.heightIn(min = 56.dp).background(Color.White, Rounded).border(3.dp, Ink, Rounded).padding(horizontal = 16.dp, vertical = 12.dp), Alignment.CenterStart) {
                if (name.isEmpty()) Text(label, color = Ink.copy(alpha = 0.6f), style = body(18.sp))
                field()
            }
        },
    )
}
