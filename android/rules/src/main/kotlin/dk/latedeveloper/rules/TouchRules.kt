package dk.latedeveloper.rules

import kotlin.math.max

/**
 * An extra for about one photo in five, or null. Never with people in it:
 * fisheye would bend a face, and light on the subject would light it differently from the rest.
 */
fun Touch.Companion.choose(scene: Scene, random: SeededRandom): Touch? {
    if (random.nextDouble() >= Proposals.TOUCH_SHARE) return null
    if (scene.faces.isNotEmpty() || scene.people.isNotEmpty()) return null
    val subject = scene.subject ?: return Touch(FISHEYE, strength = 0.3)
    return Touch(
        LIGHT, strength = 0.35,
        x = (subject.x + subject.width / 2).rounded(), y = (subject.y + subject.height / 2).rounded(),
        radius = (0.9 * max(subject.width, subject.height)).rounded(),
    )
}
