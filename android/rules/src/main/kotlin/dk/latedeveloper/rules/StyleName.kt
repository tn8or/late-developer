package dk.latedeveloper.rules

/**
 * Muted comes first: it wins when nothing else is clearly better. Vivid is for photos that have colour to bring out.
 * Every curve starts in black: one that starts above it gives strong colours to what is nearly black.
 * White stays white or very nearly, so skies and snow don't turn grey, and dark skin isn't made darker.
 */
enum class StyleName(val key: String, curve: List<Double>, saturation: Double, warmth: Double) {
    MUTED("muted", listOf(0.0, 0.225, 0.515, 0.778, 1.0), 0.95, 0.0),
    VIVID("vivid", listOf(0.0, 0.205, 0.522, 0.805, 1.0), 1.42, 0.0),
    WARM("warm", listOf(0.0, 0.225, 0.525, 0.79, 1.0), 1.25, 0.02),
    COOL("cool", listOf(0.0, 0.22, 0.512, 0.785, 1.0), 1.25, -0.02),
    MONO("mono", listOf(0.0, 0.19, 0.5, 0.795, 1.0), 0.0, 0.0);

    val style = Style(key, curve, saturation, warmth)

    private fun score(m: Measured, hasFaces: Boolean): Double = when (this) {
        MUTED -> 0.5
        // Strong colours are strong enough. Gentler on skin: with faces, only if you have kept enough vivid photos.
        VIVID -> 0.3 + 0.8 * m.saturation.coerceAtMost(0.33) - (m.saturation - 0.6).coerceAtLeast(0.0) - if (hasFaces) 0.1 else 0.0
        WARM -> 0.33 + (m.red - m.blue).coerceIn(0.0, 0.3)
        COOL -> 0.33 + (m.blue - m.red).coerceIn(0.0, 0.3) - if (hasFaces) 0.2 else 0.0
        MONO -> 0.35 + (if (isGrey(m)) 0.3 else 0.0) + if (m.p95 - m.p5 > 0.6) 0.1 else 0.0
    }

    companion object {
        fun of(key: String): StyleName? = entries.firstOrNull { it.key == key }

        private fun isGrey(m: Measured) = m.saturation < 0.03

        /**
         * A style for each photo in a series. They share one, so they belong together. A whole series in black and white gets monotonous,
         * so where that would win, only the quarter that suits it best gets it. Unless there is no colour in the photos to begin with.
         * [colour] is what the series has already, if some of it was developed before.
         */
        fun chooseSeries(photos: List<Measured>, hasFaces: Boolean, taste: Taste, colour: StyleName? = null): List<StyleName> {
            val isMono = choose(photos, hasFaces, taste) == MONO
            if (isMono && isGrey(Measured.average(photos))) return photos.map { MONO }
            val shared = colour ?: best(entries - MONO, photos, hasFaces, taste)
            if (!isMono) return photos.map { shared }
            val suited = photos.indices
                .sortedWith(compareByDescending<Int> { isGrey(photos[it]) }.thenByDescending { photos[it].p95 - photos[it].p5 }.thenBy { it })
                .take((photos.size / 4).coerceAtLeast(1))
            return photos.indices.map { if (it in suited) MONO else shared }
        }

        /** One style for all the [photos] together. */
        fun choose(photos: List<Measured>, hasFaces: Boolean, taste: Taste): StyleName = best(entries, photos, hasFaces, taste)

        private fun best(styles: List<StyleName>, photos: List<Measured>, hasFaces: Boolean, taste: Taste): StyleName {
            val m = Measured.average(photos)
            return styles.maxBy { it.score(m, hasFaces) + taste["style.${it.key}"] / 2 }
        }
    }
}
