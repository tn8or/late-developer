package dk.latedeveloper.photos

import android.graphics.BitmapFactory
import android.util.Log
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import dk.latedeveloper.darkroom.AnimalLook
import dk.latedeveloper.darkroom.Figure
import dk.latedeveloper.darkroom.resized
import dk.latedeveloper.rules.Picture
import dk.latedeveloper.rules.Sighting.Kind
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import kotlin.system.measureTimeMillis

/** The two models that tell people and animals apart, on a portrait and a cat. */
@RunWith(AndroidJUnit4::class)
class RecogniserTest {
    private val context = InstrumentationRegistry.getInstrumentation().targetContext

    private fun open(name: String) =
        InstrumentationRegistry.getInstrumentation().context.assets.open(name).use { BitmapFactory.decodeStream(it) }.toPicture()

    private fun Picture.mirrored() = Picture(width, height, IntArray(argb.size) { argb[it / width * width + width - 1 - it % width] })

    private fun alike(a: Figure, b: Figure): Double {
        fun size(x: FloatArray) = kotlin.math.sqrt(x.sumOf { it.toDouble() * it })
        return a.look.indices.sumOf { a.look[it].toDouble() * b.look[it] } / size(a.look) / size(b.look)
    }

    private fun figures(picture: Picture): List<Figure> =
        ModelEyes(context).use { eyes -> PhoneRecogniser(context, eyes).use { it.figures(picture) } }

    @Test fun aPersonIsTheSameInAnotherSizeAndMirrored() {
        val portrait = open("portrait.png")
        val one = figures(portrait).single()
        assertEquals(Kind.PERSON, one.kind)
        assertEquals(128, one.look.size)
        val smaller = figures(portrait.resized(384, 384)).single()
        val mirrored = figures(portrait.mirrored()).single()
        Log.i(TAG, "PERSON smaller ${alike(one, smaller)}, mirrored ${alike(one, mirrored)}")
        assertTrue(alike(one, smaller) > 0.8)
        assertTrue(alike(one, mirrored) > 0.5)
    }

    @Test fun aCatIsAnAnimalAndTheSameWhenMirrored() {
        val cat = open("cat.png")
        val one = figures(cat).also { found -> Log.i(TAG, "CAT ${found.map { "${it.kind} ${it.box}" }}") }.single { it.kind == Kind.ANIMAL }
        assertEquals(AnimalLook.LENGTH, one.look.size)
        val mirrored = figures(cat.mirrored()).single { it.kind == Kind.ANIMAL }
        Log.i(TAG, "CAT mirrored ${alike(one, mirrored)}")
        assertTrue(alike(one, mirrored) > 0.7)
    }

    @Test fun howLongItTakes() = ModelEyes(context).use { eyes ->
        PhoneRecogniser(context, eyes).use { recogniser ->
            for (name in listOf("portrait.png", "cat.png")) {
                val picture = open(name)
                recogniser.figures(picture)
                Log.i(TAG, "TIME recognising $name: ${measureTimeMillis { repeat(5) { recogniser.figures(picture) } } / 5} ms")
            }
        }
    }
}
