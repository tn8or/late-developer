import dk.latedeveloper.darkroom.*
import dk.latedeveloper.rules.*
import java.awt.image.BufferedImage
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import javax.imageio.IIOImage
import javax.imageio.ImageIO
import javax.imageio.ImageWriteParam
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

// Makes the site's photos from originals/, with the same rules as the app. See README.md.

/** A careless frame inside [photo]: [x] and [y] are its middle, [width] its share of the photo, [lean] degrees clockwise, [stops] of light lost. */
private class Snapshot(val photo: String, val x: Double, val y: Double, val width: Double, val lean: Double, val stops: Double)

private val slider = Snapshot("sunset", x = 0.49, y = 0.52, width = 0.54, lean = 7.0, stops = 1.0)
private val trip = listOf("beacon", "beach", "truck", "steps", "boat")

private const val WIDE = 1000
private const val TALL = 1200
private const val SEE_AT = Darkroom.SEE_AT

fun main() {
    val site = File("../../site/static/img/photos").apply { mkdirs() }

    val before = snap(read(slider.photo), slider)
    val recipe = recipes(listOf(before)).single()
    println("slider: ${Caption.done(recipe)} $recipe")
    write(before, File(site, "before.jpg"))
    write(Renderer(before, recipe).picture(), File(site, "after.jpg"))

    val photos = trip.map(::read)
    // One look for the whole series, as the app does it.
    val style = StyleName.choose(photos.map(::measured), false, Taste()).style
    for ((i, photo) in photos.withIndex()) {
        val own = Recipe(
            balance = Balance.of(measured(photo)), style = style,
            crop = Cropper.choose(Scene(photo.width.toDouble(), photo.height.toDouble(), horizon = Horizon.of(photo))),
        )
        println("trip ${i + 1} ${trip[i]}: $own")
        val done = Renderer(photo, own).picture()
        write(done.resized(640, done.height * 640 / done.width), File(site, "trip-${i + 1}.jpg"))
    }
}

private fun snap(photo: Picture, how: Snapshot): Picture {
    val share = how.width * photo.width
    val turn = -how.lean * PI / 180
    val loss = Math.pow(2.0, -how.stops)
    val argb = IntArray(WIDE * TALL)
    for (row in 0 until TALL) for (column in 0 until WIDE) {
        val sums = DoubleArray(3)
        // Four points in each pixel, for smooth edges.
        for (down in listOf(0.25, 0.75)) for (across in listOf(0.25, 0.75)) {
            val x = (column + across - WIDE / 2) / WIDE * share
            val y = (row + down - TALL / 2) / WIDE * share
            val left = (how.x * photo.width + x * cos(turn) - y * sin(turn)).toInt()
            val top = (how.y * photo.height + x * sin(turn) + y * cos(turn)).toInt()
            require(left in 0 until photo.width && top in 0 until photo.height) { "the frame leaves the photo" }
            val pixel = photo.argb[top * photo.width + left]
            for (i in 0..2) sums[i] += (pixel shr (16 - 8 * i) and 255) / 255.0 / 4
        }
        val (red, green, blue) = sums.map { (Math.pow(Math.pow(it, 2.2) * loss, 1 / 2.2) * 255 + 0.5).toInt() }
        argb[row * WIDE + column] = (255 shl 24) or (red shl 16) or (green shl 8) or blue
    }
    return Picture(WIDE, TALL, argb)
}

/** What the Android app does with each photo when it is on its own: the same models, rules and dice as in Darkroom.kt. */
private fun recipes(photos: List<Picture>): List<Recipe> {
    val seen = photos.map { it.resized(SEE_AT * it.width / maxOf(it.width, it.height), SEE_AT * it.height / maxOf(it.width, it.height)) }
    val forThings = seen.map { Letterbox.fit(it, Yolox.SIZE, Yolox.PADDING) }
    val forFaces = seen.map { Letterbox.fit(it, YuNet.SIZE, padding = 0) }
    val things = ask("yolox", forThings.map { byPixel(it.square) }).zip(forThings) { answer, box -> Yolox.things(answer, box) }
    val faces = ask("yunet", forFaces.map { byChannel(it.square) }).zip(forFaces) { answer, box ->
        var at = 0
        YuNet.faces(YuNet.outputSizes.map { size -> answer.copyOfRange(at, at + size).also { at += size } }, box)
    }
    return photos.indices.map { i ->
        val scene = Seeing.scene(seen[i], faces[i], things[i])
        val light = measured(photos[i])
        Recipe(
            balance = Balance.of(light), style = StyleName.choose(listOf(light), faces[i].isNotEmpty(), Taste()).style,
            crop = Cropper.choose(scene), touch = Touch.choose(scene, SeededRandom(Look.of(photos[i]))),
        )
    }
}

/** The models run in Python, since the app's library for them is only for Android. They are not in the repo, see README.md. */
private fun ask(model: String, questions: List<FloatArray>): List<FloatArray> {
    val folder = File("build/$model").apply { deleteRecursively(); mkdirs() }
    val files = questions.mapIndexed { i, numbers ->
        val bytes = ByteBuffer.allocate(numbers.size * 4).order(ByteOrder.LITTLE_ENDIAN)
        bytes.asFloatBuffer().put(numbers)
        File(folder, "$i.in").apply { writeBytes(bytes.array()) } to File(folder, "$i.out")
    }
    val command = listOf("python3", "see.py", "models/$model.tflite") + files.flatMap { listOf(it.first.path, it.second.path) }
    check(ProcessBuilder(command).inheritIO().start().waitFor() == 0) { "$model did not run" }
    return files.map { (_, answer) ->
        val numbers = ByteBuffer.wrap(answer.readBytes()).order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer()
        FloatArray(numbers.remaining()).also(numbers::get)
    }
}

// Blue, green, red, as ModelEyes.kt in the app has them.
private fun byPixel(picture: Picture) = FloatArray(picture.argb.size * 3) { (picture.argb[it / 3] shr 8 * (it % 3) and 255).toFloat() }
private fun byChannel(picture: Picture) = FloatArray(picture.argb.size * 3) { (picture.argb[it % picture.argb.size] shr 8 * (it / picture.argb.size) and 255).toFloat() }

/** Light and colour, measured on a small copy as the app does. */
private fun measured(photo: Picture): Measured {
    val longest = maxOf(photo.width, photo.height)
    val small = photo.resized(photo.width * 128 / longest, photo.height * 128 / longest)
    return Measured.of(small.argb.map { Colour(it shr 16 and 255, it shr 8 and 255, it and 255) })
}

private fun read(name: String): Picture {
    val image = ImageIO.read(File("originals/$name.jpg"))
    return Picture(image.width, image.height, image.getRGB(0, 0, image.width, image.height, null, 0, image.width))
}

private fun write(picture: Picture, file: File) {
    val image = BufferedImage(picture.width, picture.height, BufferedImage.TYPE_INT_RGB)
    image.setRGB(0, 0, picture.width, picture.height, picture.argb, 0, picture.width)
    val writer = ImageIO.getImageWritersByFormatName("jpeg").next()
    ImageIO.createImageOutputStream(file.apply { delete() }).use {
        writer.output = it
        writer.write(null, IIOImage(image, null, null), writer.defaultWriteParam.apply {
            compressionMode = ImageWriteParam.MODE_EXPLICIT
            compressionQuality = 0.8f
        })
    }
    writer.dispose()
}
