package dk.latedeveloper.photos

import android.content.Context
import android.util.Log
import com.google.ai.edge.litert.Accelerator
import com.google.ai.edge.litert.CompiledModel
import dk.latedeveloper.darkroom.DepthAnything
import dk.latedeveloper.darkroom.Eyes
import dk.latedeveloper.darkroom.Landmarks
import dk.latedeveloper.darkroom.Letterbox
import dk.latedeveloper.darkroom.Nima
import dk.latedeveloper.darkroom.Spot
import dk.latedeveloper.darkroom.Thing
import dk.latedeveloper.darkroom.YuNet
import dk.latedeveloper.darkroom.Yolox
import dk.latedeveloper.darkroom.resized
import dk.latedeveloper.rules.Box
import dk.latedeveloper.rules.Depth
import dk.latedeveloper.rules.Picture

/** The bundled models that find and judge, see MODELS.md. They can't tell who anyone is. On the processor, because the graphics chip isn't sure to be there in the background. */
class ModelEyes(context: Context) : Eyes, AutoCloseable {
    private val yunet = Model(context, "yunet")
    private val yolox = Model(context, "yolox")
    private val nima = Model(context, "nima")
    private val depth = Model(context, "depth")

    override fun score(picture: Picture): Double {
        val small = picture.resized(Nima.SIZE, Nima.SIZE)
        return Nima.score(nima.run(small.byPixel(RGB) { it / 127.5f - 1 }).single())
    }

    override fun faces(picture: Picture): List<Box> {
        val fitted = Letterbox.fit(picture, YuNet.SIZE, padding = 0)
        return YuNet.faces(yunet.run(fitted.square.byChannel(BGR)), fitted)
    }

    /** The faces, and where the eyes, nose and mouth are in each. Only for [PhoneRecogniser]. */
    internal fun facesWithLandmarks(picture: Picture): List<Pair<Box, List<Spot>?>> {
        val fitted = Letterbox.fit(picture, YuNet.SIZE, padding = 0)
        val answer = yunet.run(fitted.square.byChannel(BGR))
        val faces = YuNet.faces(answer, fitted)
        return faces zip Landmarks.of(faces, answer, picture, fitted)
    }

    override fun things(picture: Picture): List<Thing> {
        val fitted = Letterbox.fit(picture, Yolox.SIZE, Yolox.PADDING)
        return Yolox.things(yolox.run(fitted.square.byPixel(BGR) { it }).single(), fitted)
    }

    /** By far the largest, and not needed for every photo, so it doesn't stay in memory. */
    override fun depth(picture: Picture): Depth? = try {
        DepthAnything.depth(depth.run(DepthAnything.question(picture)).single())
    } catch (e: Exception) {
        Log.w("ModelEyes", "No depth", e)   // the photo is developed without an extra
        null
    } finally {
        depth.close()
    }

    override fun close() = listOf(yunet, yolox, nima, depth).forEach(Model::close)
}

// How far to shift a pixel for each channel.
internal val RGB = intArrayOf(16, 8, 0)
internal val BGR = intArrayOf(0, 8, 16)

/** One question at a time, from any thread. Loaded when it is first asked. */
internal class Model(private val context: Context, private val name: String) : AutoCloseable {
    private var loaded: CompiledModel? = null

    @Synchronized fun run(input: FloatArray): List<FloatArray> {
        val model = loaded ?: CompiledModel.create(context.assets, "models/$name.tflite", CompiledModel.Options(Accelerator.CPU)).also { loaded = it }
        val inputs = model.createInputBuffers()
        val outputs = model.createOutputBuffers()
        try {
            inputs.single().writeFloat(input)
            model.run(inputs, outputs)
            return outputs.map { it.readFloat() }
        } finally {
            (inputs + outputs).forEach { it.close() }
        }
    }

    @Synchronized override fun close() {
        loaded?.close()
        loaded = null
    }
}

/** Red, green and blue side by side, in the order of [shifts]. */
internal inline fun Picture.byPixel(shifts: IntArray, value: (Float) -> Float): FloatArray {
    val out = FloatArray(argb.size * 3)
    for (i in argb.indices) for (channel in 0..2) out[i * 3 + channel] = value((argb[i] shr shifts[channel] and 255).toFloat())
    return out
}

/** All of one channel, then all of the next. */
internal fun Picture.byChannel(shifts: IntArray): FloatArray {
    val out = FloatArray(argb.size * 3)
    for (channel in 0..2) for (i in argb.indices) out[channel * argb.size + i] = (argb[i] shr shifts[channel] and 255).toFloat()
    return out
}
