package dk.latedeveloper.rules

import kotlinx.serialization.Serializable

/** Exactly what is sent when the user sends an error to the developer, and all of it. */
@Serializable
data class ErrorReport(
    val version: Int = 1,
    val platform: String = "android",
    /** The maker and the model, such as "samsung SM-S942B". */
    val model: String,
    /** Android's version, such as "17". */
    val system: String,
    /** The app's version, such as "1.2". */
    val app: String,
    val build: String,
    /** What the app was doing and what went wrong. Never which photos, where they were taken or who is in them. */
    val text: String,
) {
    companion object {
        fun of(text: String, model: String, system: String, app: String, build: String) =
            ErrorReport(model = plain(model, 60), system = plain(system, 40), app = app, build = build, text = plain(text))

        /** As the website takes it: one line of plain letters, and not too long. */
        private fun plain(text: String, most: Long = 4_000) = text.codePoints().limit(most).toArray()
            .joinToString("") { if (it in 32..126) it.toChar().toString() else "?" }.ifEmpty { "unknown" }
    }
}
