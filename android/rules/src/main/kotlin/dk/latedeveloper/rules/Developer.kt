package dk.latedeveloper.rules

import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.log2
import kotlin.math.pow

internal fun toLight(value: Double): Double = if (value <= 0.04045) value / 12.92 else ((value + 0.055) / 1.055).pow(2.4)
internal fun fromLight(light: Double): Double = if (light <= 0.0031308) light * 12.92 else 1.055 * light.pow(1 / 2.4) - 0.055

/** Takes about [haze] off everything but white, and less near black, so nothing dark disappears. */
private fun withoutHaze(value: Double, haze: Double): Double = if (value <= 0) 0.0 else (1 + haze) * value * value / (value + haze)

/** Brightens by [gain], but light parts slow down before white, so white fur and clouds keep their detail. */
private fun brightened(light: Double, gain: Double): Double {
    val given = light * gain
    if (gain <= 1 || given <= 0.5) return given
    val steep = (gain - 0.5) / 0.5
    val way = ((given - 0.5) / (gain - 0.5)).coerceAtMost(1.0)
    return 0.5 + 0.5 * steep * way / (1 + (steep - 1) * way)
}

/** Takes light down by [gain], but light parts less and less towards white, so a white background stays white. */
private fun dimmed(light: Double, gain: Double): Double {
    if (light <= 0.5) return light * gain
    if (light >= 1) return light
    val middle = 0.5 * gain
    val steep = middle / (1 - middle)
    val way = (light - 0.5) / 0.5
    return middle + (1 - middle) * steep * way / (1 + (steep - 1) * way)
}

/** Brightness without its haze, with its light and with the shadows lifted. [extraStops] is the light of a touch. */
private fun lifted(brightness: Double, haze: Double, stops: Double, shadows: Double, extraStops: Double = 0.0): Double {
    val clear = toLight(withoutHaze(brightness, haze))
    val given = if (stops < 0) brightened(dimmed(clear, 2.0.pow(stops)), 2.0.pow(extraStops)) else brightened(clear, 2.0.pow(stops + extraStops))
    val before = fromLight(given).coerceAtMost(1.0)
    val dark = 1 - before
    // What is nearly black gets the least, so black stays black and its noise stays hidden.
    return before + shadows * before * before / (before + 0.03) * dark * dark * dark
}

/** How much a colour is like skin, from 0 to 1: a pale to middling red or orange, for light and dark skin alike. */
private fun likeSkin(red: Double, green: Double, blue: Double, strong: Double): Double {
    val range = red - minOf(green, blue)
    if (range <= 0 || red < maxOf(green, blue)) return 0.0
    // In degrees round the colour circle: 0 is red, 60 is yellow and -60 is magenta.
    val hue = 60 * (green - blue) / range
    return minOf(fade((hue + 60) / 50), fade((60 - hue) / 30)) * fade(strong / 0.15) * fade((0.9 - strong) / 0.35)
}

/**
 * In stops. How much lighter a face may get, the same for everyone: with more, people with dark skin
 * come out with lighter skin than they have, and nobody can tell dark skin from poor light.
 */
private const val MOST_FOR_FACES = 0.5

private const val MOST_SHADOWS = 1.5

/**
 * The stops, the shadows and the haze that the faces allow. Takes the light and the shadows down until no face gets too much,
 * and then lifts the shadows until no dark face ends up darker than in the original, as it would in front of a bright window.
 * If both can't be had, the first counts.
 */
private fun fitted(stops: Double, shadows: Double, haze: Double, curve: Curve, faces: List<Double>): Triple<Double, Double, Double> {
    /** How much lighter a face gets, in stops. */
    fun gain(brightness: Double, stops: Double, shadows: Double, haze: Double): Double {
        val face = brightness.coerceAtLeast(0.02)
        return log2(toLight(curve.at(lifted(face, haze, stops, shadows))) / toLight(face))
    }
    fun isTooLight(stops: Double, shadows: Double, haze: Double) = faces.any { gain(it, stops, shadows, haze) > MOST_FOR_FACES }
    // A light face may come down with a photo that is too bright.
    fun isTooDark(stops: Double, shadows: Double, haze: Double) = faces.any { gain(it, stops, shadows, haze) < -0.25 * ramp(it, 0.4, 0.6) }

    // Clearing haze takes the most from what is dark, more than the shadows can always give back.
    val clear = lastWhere(0.0, haze) { !isTooDark(stops.coerceAtMost(0.0), MOST_SHADOWS, it) }
    val share = lastWhere(0.0, 1.0) { !isTooLight(stops.coerceAtLeast(0.0) * it, shadows * it, clear) }
    val given = if (stops > 0) stops * share else stops
    val lift = shadows * share
    val needed = lastWhere(lift, MOST_SHADOWS) { isTooDark(given, it, clear) }
    return Triple(given, minOf(needed, lastWhere(lift, MOST_SHADOWS) { !isTooLight(given.coerceAtLeast(0.0), it, clear) }), clear)
}

/** The last value where [isTrue], if it is true up to some point and false from there. [start] if it never is. */
private fun lastWhere(start: Double, end: Double, isTrue: (Double) -> Boolean): Double {
    if (isTrue(end)) return end
    var least = start
    var most = end
    repeat(30) {
        val middle = (least + most) / 2
        if (isTrue(middle)) least = middle else most = middle
    }
    return least
}

/**
 * As much as the photo needs, and only part of the way: a good photo is left almost alone,
 * a dark evening should still be an evening, and a white beach stays white.
 * [faces] is how light each face is, see [lightOfFace]. The curve of [style] counts too, as it makes light faces lighter and dark ones darker.
 */
fun Balance.Companion.of(m: Measured, faces: List<Double>, style: Style): Balance {
    // From 0 for a photo with both dark and light in it, to 1 for one that is all alike.
    val flat = ((0.85 - (m.p95 - m.p5)) / 0.5).coerceIn(0.0, 1.0)
    val haze = (0.6 * flat * (m.p5 - 0.15)).coerceIn(0.0, 0.08)
    fun cleared(value: Double) = withoutHaze(value, haze).coerceAtLeast(0.02)

    // Between 0.46 and 0.7 the middle is left as it is.
    val middle = cleared(m.p50)
    val bright = cleared(m.p95)
    var stops = 0.7 * log2(toLight(middle.coerceIn(0.46, 0.7)) / toLight(middle))
    // The lightest parts should be nearly white, unless they are dark because they are full of colour, like a deep blue sky.
    val pale = ((0.55 - m.saturation) / 0.25).coerceIn(0.0, 1.0)
    if (bright < 0.88) stops = maxOf(stops, 0.5 * pale * log2(toLight(0.88) / toLight(bright)))
    // Light parts slow down before white, see [brightened], but too much would still wash them out.
    if (stops > 0) stops = minOf(stops, log2(1 / toLight(bright)).coerceAtLeast(0.0))
    // Dim and full of colour is the light of a stage or an evening. That is the mood, so most of it stays.
    val mood = 0.65 * ((m.saturation - 0.4) / 0.1).coerceIn(0.0, 1.0) * ((0.85 - m.p95) / 0.15).coerceIn(0.0, 1.0)
    // A photo that is full of colour looks bright as it is. With more light and all the colour of the style, grass turns neon.
    // A large dark subject pulls the average down, so grass that fills the rest counts by itself: that is what glows first.
    val grass = if (m.green >= m.red && m.green > 0) (((m.green - m.blue) / m.green - 0.24) / 0.12).coerceIn(0.0, 1.0) else 0.0
    val vibrant = maxOf(((m.saturation - 0.4) / 0.2).coerceIn(0.0, 1.0), grass)
    val kept = 1 - maxOf(mood, 0.6 * vibrant)
    if (stops > 0) stops *= kept
    stops = stops.coerceIn(-0.25, 1.0)
    // The darker the dark quarter, the more it is lifted: a black dog by a window should be seen.
    val lift = (6 * kept * (0.38 - cleared(m.p25))).coerceIn(0.0, MOST_SHADOWS)
    val (given, shadows, clear) = fitted(stops, lift, haze, Curve(style.curve), faces)
    stops = given
    val ofStyle = if (style.saturation > 1) (1 + (style.saturation - 1) * (1 - 0.6 * vibrant)) / style.saturation else 1.0
    val colour = ofStyle + 0.35 * (1 - grass) * flat.coerceAtLeast(0.5) * ((0.45 - m.saturation) / 0.3).coerceIn(0.0, 1.0)

    // Faces are never altered, and clarity would draw every line in them. Brightening brings out detail and noise by itself.
    val clarity = if (faces.isNotEmpty()) 0.0 else (0.55 + 0.15 * flat) * (1 - 0.35 * stops.coerceIn(0.0, 1.0))

    // A cast is removed only in part, and strong colours are taken to be meant.
    fun gain(channel: Double): Double =
        if (m.saturation > 0.45 || channel <= 0 || m.green <= 0) 1.0 else (m.green / channel).pow(0.3).coerceIn(0.92, 1.08)
    return Balance(
        stops.rounded(), shadows.rounded(), gain(m.red).rounded(), 1.0, gain(m.blue).rounded(),
        clear.rounded(), colour.rounded(), clarity.rounded(),
        skin = if (faces.isNotEmpty()) 1.0 else 0.0, // More colour would make people pink.
    )
}

/**
 * Turns a colour in the original into a colour in the result. Every pixel goes
 * through the same steps, so a face gets the light of the rest and nothing else. In a photo with faces,
 * everything with the colour of skin is left out when the colours are brought out, whoever or whatever it is.
 */
class Developer(private val balance: Balance, private val style: Style) {
    private val curve = Curve(style.curve)
    private val saturation = style.saturation * balance.colour

    /** [extraStops] is the light of a touch at this place, see [Geometry.extraStops]. */
    fun develop(colour: Colour, extraStops: Double = 0.0): Colour {
        val out = DoubleArray(3)
        develop(colour.red / 255.0, colour.green / 255.0, colour.blue / 255.0, extraStops, out)
        return Colour(toByte(out[0]), toByte(out[1]), toByte(out[2]))
    }

    /**
     * The same from 0 to 1, into [out] so that drawing a picture doesn't make an object per pixel.
     * A little can land outside 0 to 1. [toByte] cuts it off, after [ColourTable] has read in between.
     */
    internal fun develop(redIn: Double, greenIn: Double, blueIn: Double, extraStops: Double, out: DoubleArray) {
        // A cast is taken off what has it. White fur in the light of a window is blue already, and must not turn bluer.
        val cast = cast(redIn, greenIn, blueIn)
        val red = toLight(redIn) * (1 + (balance.red - 1) * cast)
        val green = toLight(greenIn) * balance.green
        val blue = toLight(blueIn) * (1 + (balance.blue - 1) * cast)

        // Brightness loses its haze, gets its light, and goes through the shadows and the curve, and the colours follow in proportion.
        val light = lightOf(red, green, blue)
        val after = curve.at(lifted(fromLight(light), balance.haze, balance.exposure, balance.shadows, extraStops))
        val scale = if (light > 1e-6) toLight(after) / light else 0.0

        val r = if (scale > 0) fromLight(red * scale) else after
        val g = if (scale > 0) fromLight(green * scale) else after
        val b = if (scale > 0) fromLight(blue * scale) else after

        // Pale colours gain the most, and what is already strong much less, so yellow wood and green grass don't glow.
        val most = maxOf(r, g, b)
        val strong = if (most > 0) (most - minOf(r, g, b)) / most else 0.0
        val spared = if (saturation > 1) maxOf(balance.skin * likeSkin(r, g, b, strong), windowLight(redIn, greenIn, blueIn, strong)) else 0.0
        val more = if (saturation > 1) 1 + (saturation - 1) * (1 - 0.8 * strong) * (1 - spared) else saturation
        out[0] = (after + (r - after) * more) * (1 + style.warmth)
        out[1] = after + (g - after) * more
        out[2] = (after + (b - after) * more) * (1 - style.warmth)
        soften(out, fullness(redIn, greenIn, blueIn))
    }

    /** For each light from 0 to 255: how much larger a detail must be before developing, to come out as it was. Only for light parts. */
    internal fun lostDetail(): DoubleArray {
        val out = DoubleArray(3)
        val after = DoubleArray(256) { grey -> (grey / 255.0).let { develop(it, it, it, 0.0, out) }; brightness(out[0], out[1], out[2]) * 255 }
        return DoubleArray(256) { grey ->
            val from = maxOf(grey - 12, 0)
            val to = minOf(grey + 12, 255)
            val steep = (after[to] - after[from]) / (to - from)
            (1 / maxOf(steep, 0.5) - 1).coerceAtLeast(0.0) * fade((grey / 255.0 - 0.5) / 0.2)
        }
    }

    /** From 0 to 1: how much of the cast that the balance takes off this colour has. */
    private fun cast(red: Double, green: Double, blue: Double): Double {
        val most = maxOf(red, green, blue)
        if (balance.red == balance.blue || most <= 0) return 1.0
        val warm = (red - blue) / most
        return fade((if (balance.red < balance.blue) warm else -warm) / 0.2)
    }

    /** From 0 to 1: how much a colour is pale and bluish in a photo that is warm as a whole, like white fur by a window. */
    private fun windowLight(red: Double, green: Double, blue: Double, strong: Double): Double {
        val most = maxOf(red, green, blue)
        if (balance.red >= balance.blue || most <= 0) return 0.0
        return fade((balance.blue / balance.red - 1) / 0.05) * fade((blue - red) / most / 0.18) * fade((0.5 - strong) / 0.2)
    }

    /**
     * Strong colours give way gradually before the top, so light and dark parts of a coloured lamp don't end up the same.
     * What was as strong in the original may stay so: [original] is its [fullness].
     */
    private fun soften(out: DoubleArray, original: Double) {
        // Too bright to show: mostly darker and only a little paler, so a blue sky stays as blue as it was.
        val most = maxOf(out[0], out[1], out[2])
        if (most > 1) for (i in 0..2) out[i] *= 1 - 0.7 * (1 - 1 / most)
        val light = lightOf(out[0], out[1], out[2])
        if (light <= 0 || light >= 1) return
        val full = fullness(out[0], out[1], out[2])
        val start = original.coerceIn(0.8, 1.0)
        if (full <= start) return
        val room = 1 - start
        val soft = (if (room < 1e-6) start else start + room * (1 - exp((start - full) / room))) / full
        // Next to white hardly any colour fits, and there it is cut off as before.
        val share = 1 - (1 - soft) * fade((1 - light) / 0.25)
        for (i in 0..2) out[i] = light + (out[i] - light) * share
    }
}

private fun lightOf(red: Double, green: Double, blue: Double) = 0.2126 * red + 0.7152 * green + 0.0722 * blue

/** How far a colour is from grey towards the brightest there is with the same light, which is 1. More can't be shown. */
private fun fullness(red: Double, green: Double, blue: Double): Double {
    val light = lightOf(red, green, blue)
    if (light <= 0 || light >= 1) return 0.0
    return (maxOf(red, green, blue) - light) / (1 - light)
}

/** From 0 to 1 and smooth at both ends, so [ColourTable] can read in between. */
private fun fade(value: Double): Double {
    val way = value.coerceIn(0.0, 1.0)
    return way * way * (3 - 2 * way)
}

internal fun toByte(value: Double): Int = floor(value.coerceIn(0.0, 1.0) * 255 + 0.5).toInt()

/** A smooth curve through evenly spaced points that never turns back between them (Fritsch and Butland). */
internal class Curve(private val points: List<Double>) {
    private val steps = points.zipWithNext { a, b -> b - a }
    private val slopes = points.indices.map { i ->
        if (i == 0) return@map steps.first()
        if (i == points.lastIndex) return@map steps.last()
        val (before, after) = steps[i - 1] to steps[i]
        if (before * after <= 0) 0.0 else 2 * before * after / (before + after)
    }

    fun at(x: Double): Double {
        val position = x.coerceIn(0.0, 1.0) * steps.size
        val i = position.toInt().coerceAtMost(steps.size - 1)
        val t = position - i
        val u = 1 - t
        return points[i] * (1 + 2 * t) * u * u + slopes[i] * t * u * u + points[i + 1] * t * t * (3 - 2 * t) - slopes[i + 1] * t * t * u
    }
}
