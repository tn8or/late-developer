import dk.latedeveloper.darkroom.Horizon
import dk.latedeveloper.darkroom.resized
import dk.latedeveloper.rules.*
import java.awt.image.BufferedImage
import java.io.File
import javax.imageio.IIOImage
import javax.imageio.ImageIO
import javax.imageio.ImageWriteParam
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

// Makes the site's photos from originals/, with the same rules as the app. See README.md.

/** A careless frame inside [photo]: [x] and [y] are its middle, [width] its share of the photo, [lean] degrees clockwise, [stops] of light lost. */
private class Snapshot(val photo: String, val x: Double, val y: Double, val width: Double, val lean: Double, val stops: Double, val subject: Box)

private val slider = Snapshot("marina", x = 0.51, y = 0.5, width = 0.5, lean = 4.0, stops = 1.4, subject = Box(0.525, 0.615, 0.2, 0.16))
private val trip = listOf("beacon", "beach", "truck", "steps", "boat")

private const val WIDE = 1000
private const val TALL = 1200

fun main() {
    val site = File("../../site/static/img/photos").apply { mkdirs() }

    val before = snap(read(slider.photo), slider)
    // On a phone, a model finds these two. Here they are known.
    val scene = Scene(WIDE.toDouble(), TALL.toDouble(), horizon = slider.lean, subject = inFrame(slider))
    val light = measured(before)
    // Warm, as for someone who has kept warm photos before. The rules would start with muted.
    val recipe = Recipe(balance = Balance.of(light), style = StyleName.WARM.style, crop = Cropper.choose(scene))
    println("slider: $recipe")
    val after = Renderer(before, recipe).picture()
    write(before, File(site, "before.jpg"))
    write(after, File(site, "after.jpg"))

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

/** Where the subject ends up in the frame. */
private fun inFrame(how: Snapshot): Box {
    val photo = read(how.photo)
    val share = how.width * photo.width
    val turn = how.lean * PI / 180
    val corners = listOf(how.subject.x, how.subject.right).flatMap { x -> listOf(how.subject.y, how.subject.bottom).map { y -> x to y } }.map { (x, y) ->
        val across = (x - how.x) * photo.width
        val down = (y - how.y) * photo.height
        Point((across * cos(turn) - down * sin(turn)) / share + 0.5, (across * sin(turn) + down * cos(turn)) / share * WIDE / TALL + 0.5)
    }
    val left = corners.minOf { it.x }
    val top = corners.minOf { it.y }
    return Box(left, top, corners.maxOf { it.x } - left, corners.maxOf { it.y } - top)
}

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
