import dk.latedeveloper.darkroom.*
import dk.latedeveloper.rules.*
import java.awt.image.BufferedImage
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import javax.imageio.IIOImage
import javax.imageio.ImageIO
import javax.imageio.ImageWriteParam

// Makes the site's photos from originals/, with the same rules as the app. See README.md.

private val trip = listOf("beacon", "beach", "truck", "steps", "boat")

private const val SEE_AT = Darkroom.SEE_AT

fun main() {
    val site = File("../../site/static/img/photos").apply { mkdirs() }

    val before = read("rabbit")
    val recipe = recipe(before)
    println("slider: ${Caption.done(recipe)} $recipe")
    write(before.resized(900, 1200), File(site, "before.jpg"))
    write(Renderer(before, recipe).picture().resized(900, 1200), File(site, "after.jpg"))

    val photos = trip.map(::read)
    // One look for the whole series, as the app does it.
    val style = StyleName.choose(photos.map(::measured), false, Taste()).style
    for ((i, photo) in photos.withIndex()) {
        val own = Recipe(
            balance = Balance.of(measured(photo), faces = emptyList(), style), style = style,
            crop = Cropper.choose(Scene(photo.width.toDouble(), photo.height.toDouble(), horizon = Horizon.of(photo))),
        )
        println("trip ${i + 1} ${trip[i]}: $own")
        val done = Renderer(photo, own).picture()
        write(done.resized(640, done.height * 640 / done.width), File(site, "trip-${i + 1}.jpg"))
    }
}

/** What the Android app does with a photo on its own: the same models and rules as in Darkroom.kt, except that depth is not measured. */
private fun recipe(photo: Picture): Recipe {
    val seen = photo.resized(SEE_AT * photo.width / maxOf(photo.width, photo.height), SEE_AT * photo.height / maxOf(photo.width, photo.height))
    val faces = Letterbox.fit(seen, YuNet.SIZE, padding = 0).let { box ->
        val answer = ask("yunet", listOf(byChannel(box.square))).single()
        var at = 0
        YuNet.faces(YuNet.outputSizes.map { size -> answer.copyOfRange(at, at + size).also { at += size } }, box)
    }
    val scene = Seeing.scene(seen, faces, Seeing.things(seen, ::things))
    val light = measured(photo)
    val style = StyleName.choose(listOf(light), faces.isNotEmpty(), Taste()).style
    return Recipe(
        balance = Balance.of(light, faces.map(seen::lightOfFace), style), style = style,
        crop = Cropper.choose(scene, Seeing.turned(seen, scene, ::things)),
        // Without the model that measures depth no photo gets an extra, see README.md.
        touch = Touch.choose(scene, seen, depth = null),
    )
}

private fun things(picture: Picture): List<Thing> =
    Letterbox.fit(picture, Yolox.SIZE, Yolox.PADDING).let { Yolox.things(ask("yolox", listOf(byPixel(it.square))).single(), it) }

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
