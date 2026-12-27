package dk.latedeveloper.rules

/**
 * How far the app may go with a photo. The user chooses, and each step allows what the ones before it do.
 * The keys are stored and shared with iPhone and Mac.
 */
enum class Freedom(val key: String) {
    /** Light, colour, crop and touches, all worked out from the photo itself. */
    NATURAL("natural"),
    /** May also repair the photo, such as a shaken one, even if a model has to fill in detail. */
    STEADY("steady"),
    /** Free generative editing. Nothing is built. */
    WILD("wild");

    /** Whether the apps can do it yet. A step that isn't ready can be shown, but not chosen. */
    val isReady: Boolean get() = this == NATURAL

    val mayRepair: Boolean get() = this != NATURAL

    /** Faces get the light and colour of the rest of the photo and nothing else. A repair has to leave them as they are. */
    val mayRepairFaces: Boolean get() = false

    companion object {
        /** A choice is only worth showing when there is more than one thing to choose. */
        val isChoice: Boolean get() = entries.count { it.isReady } > 1

        /** What a [stored] choice means in this version. Anything unknown or not ready is natural, never something bolder. */
        fun chosen(stored: String?): Freedom = entries.firstOrNull { it.key == stored && it.isReady } ?: NATURAL
    }
}
