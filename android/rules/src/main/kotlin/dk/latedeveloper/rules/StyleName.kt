package dk.latedeveloper.rules

/** Muted comes first: it wins when nothing else is clearly better. */
enum class StyleName(val key: String, curve: List<Double>, saturation: Double, warmth: Double) {
    MUTED("muted", listOf(0.02, 0.25, 0.5, 0.74, 0.97), 0.85, 0.0),
    WARM("warm", listOf(0.03, 0.26, 0.51, 0.75, 0.97), 0.9, 0.03),
    COOL("cool", listOf(0.02, 0.24, 0.49, 0.74, 0.97), 0.85, -0.025),
    MONO("mono", listOf(0.01, 0.22, 0.5, 0.78, 0.98), 0.0, 0.0);

    val style = Style(key, curve, saturation, warmth)

    private fun score(m: Measured, hasFaces: Boolean): Double = when (this) {
        MUTED -> 0.5
        WARM -> 0.35 + (1.5 * (m.red - m.blue)).coerceIn(0.0, 0.3)
        COOL -> 0.35 + (1.5 * (m.blue - m.red)).coerceIn(0.0, 0.3) - if (hasFaces) 0.2 else 0.0
        MONO -> 0.35 + (if (m.saturation < 0.12) 0.3 else 0.0) + if (m.p95 - m.p5 > 0.6) 0.1 else 0.0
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
