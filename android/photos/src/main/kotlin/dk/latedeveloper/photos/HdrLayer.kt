package dk.latedeveloper.photos

import android.annotation.TargetApi
import android.graphics.Bitmap
import android.graphics.Color
import android.graphics.Gainmap
import android.os.Build
import dk.latedeveloper.rules.Balance
import dk.latedeveloper.rules.Picture
import dk.latedeveloper.rules.Recipe
import dk.latedeveloper.rules.Renderer
import dk.latedeveloper.rules.Style
import dk.latedeveloper.rules.Touch

/** The layer in a photo that says how much brighter than white each spot is, for screens that can show it. */
@TargetApi(Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
class HdrLayer private constructor(private val gainmap: Gainmap, private val picture: Picture) {
    /** Puts the layer on [copy], cropped, turned and bent like the photo. How bright each spot is stays as it was. */
    fun addTo(copy: Bitmap, recipe: Recipe) {
        val shape = Recipe(balance = Balance.none, style = Style.none, crop = recipe.crop, touch = recipe.touch?.takeIf { it.kind == Touch.FISHEYE })
        val layer = Gainmap(Renderer(picture, shape).picture().toBitmap())
        gainmap.ratioMin.let { layer.setRatioMin(it[0], it[1], it[2]) }
        gainmap.ratioMax.let { layer.setRatioMax(it[0], it[1], it[2]) }
        gainmap.gamma.let { layer.setGamma(it[0], it[1], it[2]) }
        gainmap.epsilonSdr.let { layer.setEpsilonSdr(it[0], it[1], it[2]) }
        gainmap.epsilonHdr.let { layer.setEpsilonHdr(it[0], it[1], it[2]) }
        layer.displayRatioForFullHdr = gainmap.displayRatioForFullHdr
        layer.minDisplayRatioForHdrTransition = gainmap.minDisplayRatioForHdrTransition
        copy.gainmap = layer
    }

    companion object {
        /** Null for a photo without one. */
        fun of(photo: Bitmap): HdrLayer? {
            val gainmap = photo.gainmap ?: return null
            val stored = gainmap.gainmapContents
            val picture = stored.toPicture()
            // A grey layer is stored as see-through instead of as colour.
            if (stored.config == Bitmap.Config.ALPHA_8) for (i in picture.argb.indices) {
                val value = Color.alpha(picture.argb[i])
                picture.argb[i] = Color.rgb(value, value, value)
            }
            return HdrLayer(gainmap, picture)
        }
    }
}
