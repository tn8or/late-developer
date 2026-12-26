package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.Picture

/** Test photos are drawn, never real ones. */
fun drawn(width: Int, height: Int, colour: (x: Int, y: Int) -> Int) =
    Picture(width, height, IntArray(width * height) { colour(it % width, it / width) })

fun grey(value: Int): Int = (255 shl 24) or (value shl 16) or (value shl 8) or value

/** Sky over sea, with the horizon leaning [lean] degrees clockwise. */
fun sea(lean: Double, width: Int = 640, height: Int = 480, sky: Int = 210, water: Int = 90): Picture {
    val slope = Math.tan(Math.toRadians(lean))
    return drawn(width, height) { x, y ->
        val horizon = height * 0.45 + slope * (x - width / 2.0)
        val covered = (y + 0.5 - horizon).coerceIn(0.0, 1.0)
        grey((sky + (water - sky) * covered).toInt() + if (covered == 1.0) (x * 7 + y * 13) % 9 else 0)
    }
}
