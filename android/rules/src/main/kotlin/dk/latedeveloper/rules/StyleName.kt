package dk.latedeveloper.rules

/**
 * Muted comes first: it wins when nothing else is clearly better. Vivid is for photos that have colour to bring out.
 * Every curve starts in black: one that starts above it gives strong colours to what is nearly black.
 * White stays white or very nearly, so skies and snow don't turn grey, and dark skin isn't made darker.
 */
enum class StyleName(val key: String, curve: List<Double>, saturation: Double, warmth: Double) {
    MUTED("muted", listOf(0.0, 0.245, 0.51, 0.77, 0.99), 0.95, 0.0),
    VIVID("vivid", listOf(0.0, 0.24, 0.515, 0.785, 1.0), 1.15, 0.0),
    WARM("warm", listOf(0.0, 0.25, 0.52, 0.78, 1.0), 1.05, 0.02),
    COOL("cool", listOf(0.0, 0.24, 0.505, 0.775, 1.0), 1.05, -0.02),
    MONO("mono", listOf(0.0, 0.21, 0.5, 0.79, 1.0), 0.0, 0.0);

    val style = Style(key, curve, saturation, warmth)

    private fun score(m: Measured, hasFaces: Boolean): Double = when (this) {
        MUTED -> 0.5
        // Strong colours are strong enough. Gentler on skin: with faces, only if you have kept enough vivid photos.
        VIVID -> 0.3 + 0.8 * m.saturation.coerceAtMost(0.33) - (m.saturation - 0.6).coerceAtLeast(0.0) - if (hasFaces) 0.1 else 0.0
        WARM -> 0.33 + (m.red - m.blue).coerceIn(0.0, 0.3)
        COOL -> 0.33 + (m.blue - m.red).coerceIn(0.0, 0.3) - if (hasFaces) 0.2 else 0.0
        MONO -> 0.35 + (if (m.saturation < 0.03) 0.3 else 0.0) + if (m.p95 - m.p5 > 0.6) 0.1 else 0.0
    }

    companion object {
        fun of(key: String): StyleName? = entries.firstOrNull { it.key == key }

        /** One style for all the [photos], which is one photo or a whole series. */
        fun choose(photos: List<Measured>, hasFaces: Boolean, taste: Taste): StyleName {
            val m = Measured.average(photos)
            return entries.maxBy { it.score(m, hasFaces) + taste["style.${it.key}"] / 2 }
        }
    }
}
