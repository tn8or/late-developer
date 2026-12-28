package dk.latedeveloper.rules

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonPrimitive

/** How one photo is developed: plain values that both apps apply with the same maths. */
@Serializable
data class Recipe(
    val version: Int = 1,
    val balance: Balance,
    val style: Style,
    val crop: Crop? = null,
    val touch: Touch? = null,
    /** Seconds into the photo's own video, when a frame from there is used instead of the photo. See [Sharper]. */
    val moment: Double? = null,
)

/** What this photo needs on its own, before the style. */
@Serializable
data class Balance(
    /** In stops. */
    val exposure: Double,
    /** How much dark parts are lifted, from 0 to 1. */
    val shadows: Double,
    val red: Double,
    val green: Double,
    val blue: Double,
    /** How much brightness is taken off as haze, from 0 to 1. */
    val haze: Double = 0.0,
    /** Above 1 brings out the colours of a photo that is flat and grey. */
    val colour: Double = 1.0,
    /** How much small differences in brightness stand out, from 0 to 1. Always 0 for a photo with faces. */
    val clarity: Double = 0.0,
    /** How much of the extra colour is kept away from colours like skin, from 0 to 1. Always 1 for a photo with faces. */
    val skin: Double = 0.0,
) {
    companion object {
        val none = Balance(0.0, 0.0, 1.0, 1.0, 1.0)
    }
}

/** The look. The values are stored, not only the name, so a later change of a style leaves old recipes alone. */
@Serializable
data class Style(
    val name: String,
    /** Brightness out for brightness in at 0, 0.25, 0.5, 0.75 and 1. */
    val curve: List<Double>,
    val saturation: Double,
    /** Above 0 is warmer, below is cooler. */
    val warmth: Double,
) {
    companion object {
        /** Leaves every colour as it is, for drawing only the crop and the bend of a recipe. */
        val none = Style("none", listOf(0.0, 0.25, 0.5, 0.75, 1.0), saturation = 1.0, warmth = 0.0)
    }
}

/** The part to keep, from 0 to 1 of the photo after turning it [angle] degrees clockwise about its middle. */
@Serializable
data class Crop(val x: Double, val y: Double, val width: Double, val height: Double, val angle: Double)

/**
 * The occasional extra. "fisheye" bends the picture. "light" is at [x] and [y] in the original, and [radius] is a share of its longer side.
 * "bokeh" blurs what is farther away than [focus] in the photo's [Depth]. Its strength is the largest radius of the blur, as a share of
 * the longer side, and [x], [y], [width] and [height] are where the subject is, if it isn't people.
 */
@Serializable
data class Touch(
    val kind: String,
    val strength: Double,
    val x: Double? = null,
    val y: Double? = null,
    val radius: Double? = null,
    val width: Double? = null,
    val height: Double? = null,
    val focus: Double? = null,
) {
    companion object {
        const val FISHEYE = "fisheye"
        const val LIGHT = "light"
        const val BOKEH = "bokeh"
    }
}

/** The stored format. shared-tests/recipes.json pins it down. */
object RecipeJson {
    const val VERSION = 1

    val json = Json {
        encodeDefaults = true
        explicitNulls = false
        ignoreUnknownKeys = true
    }

    fun encode(suggestion: Suggestion): String = json.encodeToString(Suggestion.serializer(), suggestion)

    /** Null if it was written by a newer version of the app, which must then be left as it is. */
    fun decode(text: String): Suggestion? {
        val stored = json.parseToJsonElement(text) as JsonObject
        if (stored.getValue("version").jsonPrimitive.int > VERSION) return null
        return json.decodeFromJsonElement(Suggestion.serializer(), stored)
    }
}

/** Four decimals are plenty, and keep recipes small and alike. */
internal fun Double.rounded(): Double = Math.floor(this * 10_000 + 0.5) / 10_000
