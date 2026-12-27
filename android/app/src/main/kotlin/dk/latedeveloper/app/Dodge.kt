package dk.latedeveloper.app

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics

enum class Mood { IDLE, WORKING, READY, PLEASED, SHRUG, ASLEEP }

val Ink = Color(0xFF23121B)
val Yellow = Color(0xFFFFC629)
val Orange = Color(0xFFFF5A43)
val Blue = Color(0xFF2F5BEA)
val FilmBrown = Color(0xFF6B3147)
val Cream = Color(0xFFFFF6EA)
private val Lid = Color(0xFFFF8D78)

/** Dodge, the film canister in an apron. Drawn in the 240 by 300 grid of the sketch. [look] moves the eyes, from -7 to 7. */
@Composable
fun Dodge(mood: Mood, modifier: Modifier = Modifier, look: Float = when (mood) { Mood.SHRUG -> 5f; Mood.READY -> 6f; else -> 0f }, film: Boolean = true) {
    val name = stringResource(R.string.dodge)
    Canvas(modifier.aspectRatio(4 / 5f).semantics { contentDescription = name }) {
        scale(size.width / 240, pivot = Offset.Zero) {
            drawOval(Ink.copy(alpha = 0.16f), Offset(38f, 277f), Size(164f, 18f))
            if (film) {
                shape("M60 72H12l8 11-8 11 8 11-8 11H60Z", FilmBrown, 5f)
                for (x in listOf(22f, 34f, 46f)) for (y in listOf(77f, 105f)) block(x, y, 6f, 6f, 1.5f, Cream)
            }
            line("M96 226V268M144 226V268", Ink, 12f, StrokeCap.Butt)
            shape("M76 284q0-20 18-20h13v20ZM164 284q0-20-18-20h-13v20Z", Orange, 5f)
            block(102f, 14f, 36f, 26f, 6f, Ink)
            block(57f, 50f, 126f, 164f, 0f, Cream)
            block(158f, 53f, 22f, 158f, 0f, Color(0xFFF1D9CB))
            block(58f, 150f, 124f, 61f, 0f, Blue)
            block(158f, 150f, 24f, 61f, 0f, Color(0xFF2347BE))
            line("M57 150H183", Ink, 5f, StrokeCap.Butt)
            line("M57 50H183V214H57Z", Ink, 5f, StrokeCap.Butt)
            shape("M98 172h44v18q0 8-8 8h-28q-8 0-8-8Z", Color(0xFF5C83FF), 4f)
            line("M124 178l5-22M133 178l3-22", Yellow, 4f)
            block(46f, 34f, 148f, 26f, 11f, Ink)
            block(58f, 40f, 60f, 5f, 2.5f, Color(0xFF6B4456))
            block(46f, 206f, 148f, 25f, 11f, Ink)
            face(mood, look)
            arms(mood)
        }
    }
}

private fun DrawScope.face(mood: Mood, look: Float) {
    val asleep = mood == Mood.ASLEEP
    for (x in listOf(97f, 143f)) dot(x, 98f, 20f, if (asleep) Lid else Color.White)
    if (asleep) {
        line("M80 104q17 10 34 0M126 104q17 10 34 0", Ink, 5f)
    } else {
        for (x in listOf(97f, 143f)) drawCircle(Ink, 7.5f, Offset(x + look, if (mood == Mood.WORKING) 108f else 103f))
        shape("M77 96A20 20 0 0 1 117 96ZM123 96A20 20 0 0 1 163 96Z", Lid, 5f)
    }
    if (mood == Mood.PLEASED || mood == Mood.SHRUG) line("M130 66q14-8 28 2", Ink, 6f)
    line(when (mood) {
        Mood.PLEASED -> "M106 132H128Q136 132 139 127"
        Mood.SHRUG -> "M108 134Q120 128 132 134"
        else -> "M108 132H132"
    }, Ink, 5f)
}

private fun DrawScope.arms(mood: Mood) {
    fun arm(path: String, x: Float, y: Float) {
        line(path, Ink, 11f)
        dot(x, y, 14f, Yellow)
    }
    when (mood) {
        Mood.IDLE, Mood.ASLEEP -> { arm("M57 160Q28 176 38 202", 38f, 204f); arm("M183 160Q212 176 202 202", 202f, 204f) }
        Mood.WORKING -> { arm("M57 160Q34 200 74 222", 78f, 224f); arm("M183 160Q206 200 166 222", 162f, 224f) }
        Mood.READY -> { arm("M57 160Q18 176 48 194", 52f, 194f); arm("M183 160Q222 140 214 84", 214f, 76f) }
        Mood.SHRUG -> { arm("M57 162Q28 184 12 152", 10f, 146f); arm("M183 162Q212 184 228 152", 230f, 146f) }
        Mood.PLEASED -> {
            arm("M57 160Q28 176 38 202", 38f, 204f)
            line("M183 160Q220 172 214 130", Ink, 11f)
            // A thumb.
            block(207f, 94f, 13f, 26f, 6.5f, Yellow)
            drawRoundRect(Ink, Offset(207f, 94f), Size(13f, 26f), CornerRadius(6.5f), Stroke(5f))
            dot(214f, 124f, 14f, Yellow)
        }
    }
}

private val paths = HashMap<String, Path>()
private fun path(data: String): Path = paths.getOrPut(data) { PathParser().parsePathString(data).toPath() }

private fun DrawScope.shape(data: String, fill: Color, edge: Float) {
    drawPath(path(data), fill)
    drawPath(path(data), Ink, style = Stroke(edge, join = StrokeJoin.Round))
}

private fun DrawScope.line(data: String, colour: Color, width: Float, cap: StrokeCap = StrokeCap.Round) =
    drawPath(path(data), colour, style = Stroke(width, cap = cap))

private fun DrawScope.dot(x: Float, y: Float, radius: Float, fill: Color) {
    drawCircle(fill, radius, Offset(x, y))
    drawCircle(Ink, radius, Offset(x, y), style = Stroke(5f))
}

private fun DrawScope.block(x: Float, y: Float, width: Float, height: Float, round: Float, fill: Color) =
    drawRoundRect(fill, Offset(x, y), Size(width, height), CornerRadius(round))
