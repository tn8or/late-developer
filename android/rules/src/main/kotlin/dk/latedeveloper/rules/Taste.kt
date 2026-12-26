package dk.latedeveloper.rules

/** What the user tends to keep: a weight from -0.3 to 0.3 per key, such as "style.warm" or "kind.series". */
data class Taste(val weights: Map<String, Double> = emptyMap()) {
    operator fun get(key: String): Double = (weights[key] ?: 0.0).coerceIn(-LIMIT, LIMIT)

    /** Each decision moves the weight a quarter of the way to its limit. */
    fun after(key: String, kept: Boolean): Taste {
        val old = this[key]
        return Taste(weights + (key to old + STEP * ((if (kept) LIMIT else -LIMIT) - old)))
    }

    /** How often something is chosen, from its starting share. */
    internal fun share(key: String, base: Double): Double = base * (1 + 2 * this[key])

    private companion object {
        const val LIMIT = 0.3
        const val STEP = 0.25
    }
}
