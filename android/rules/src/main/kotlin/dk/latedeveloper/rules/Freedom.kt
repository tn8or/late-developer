package dk.latedeveloper.rules

/**
 * How far the app may go with a photo. The user chooses, and each step allows what the ones before it do.
 * The keys are stored and shared with iPhone and Mac.
 */
enum class Freedom(val key: String) {
    /** Classic developing: light, colour, crop and touches, all worked out from the photo itself. */
    CLASSIC("classic"),
    /** Hold the camera still: may also repair the photo, such as a shaken one, even if a model has to fill in detail. */
    STEADY("steady"),
    /** AI balalaika: free generative editing. Nothing is built. */
    WILD("wild");

    /** Whether the apps can do it yet. A step that isn't ready can be shown, but not chosen. */
    val isReady: Boolean get() = this == CLASSIC

    /** Faces too. Without this, a face gets the light and colour of the rest of the photo and nothing else. */
    val mayRepair: Boolean get() = this != CLASSIC

    companion object {
        /** A choice is only worth showing when there is more than one thing to choose. */
        val isChoice: Boolean get() = entries.count { it.isReady } > 1

        /** What a [stored] choice means in this version. Anything unknown or not ready is classic, never something bolder. */
        fun chosen(stored: String?): Freedom = entries.firstOrNull { it.key == stored && it.isReady } ?: CLASSIC
    }
}
