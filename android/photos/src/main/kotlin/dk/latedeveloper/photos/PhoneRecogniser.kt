package dk.latedeveloper.photos

import android.content.Context
import dk.latedeveloper.darkroom.AnimalLook
import dk.latedeveloper.darkroom.Figure
import dk.latedeveloper.darkroom.Figures
import dk.latedeveloper.darkroom.Recogniser
import dk.latedeveloper.darkroom.Seeing
import dk.latedeveloper.darkroom.UprightFace
import dk.latedeveloper.rules.Picture
import dk.latedeveloper.rules.Sighting.Kind

/**
 * Tells people and animals apart, with two models that are only loaded when someone is found. Close it after a run.
 * Go through [dk.latedeveloper.darkroom.AddressBook], which only asks when the user has said yes.
 */
class PhoneRecogniser(context: Context, private val eyes: ModelEyes) : Recogniser, AutoCloseable {
    private val sface = Model(context, "sface")
    private val who = Model(context, "who")

    override fun figures(picture: Picture): List<Figure> {
        val things = Seeing.things(picture, eyes::things)
        val found = eyes.facesWithLandmarks(picture)
        val people = Figures.people(picture, found.map { it.first }, things).mapNotNull { i ->
            val (box, landmarks) = found[i]
            landmarks?.let { Figure(Kind.PERSON, box, sface.run(UprightFace.of(picture, it).byPixel(RGB) { it }).single()) }
        }
        return people + Figures.animals(picture, things).map { box ->
            Figure(Kind.ANIMAL, box, who.run(AnimalLook.question(picture, box).byPixel(RGB) { it }).single())
        }
    }

    override fun close() = listOf(sface, who).forEach(Model::close)
}
