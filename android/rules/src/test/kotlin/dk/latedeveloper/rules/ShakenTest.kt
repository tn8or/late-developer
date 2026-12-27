package dk.latedeveloper.rules

import kotlinx.serialization.json.JsonObject
import org.junit.Assert.assertEquals
import org.junit.Test

class ShakenTest {
    @Test fun tellsAShakenPhotoFromASharpOne() = Shared.cases("shaken.json", "pictures").forEach { case ->
        val chance = Shaken.chance(squares(case))
                assertEquals("${case.text("name")}: $chance", case.flag("isShaken"), chance > 0.5)
        assertEquals(case.text("name"), case.number("chance")!!, chance, 0.0001)
    }

    /** Grey squares, smeared by a camera that moves while the picture is taken. What is in `still` moves along with it. */
    private fun squares(case: JsonObject): Picture {
        val (width, height) = case.at("size")!!.numbers.map { it.toInt() }
        val side = case.number("square")!!.toInt()
        val across = width / side + 1
        val random = SeededRandom(1uL)
        val greys = List(across * (height / side + 1)) { random.nextIndex(256) }
        val (right, down, steps) = case.at("move")?.numbers?.map { it.toInt() } ?: listOf(0, 0, 1)
        val still = case.at("still")?.numbers
        return Picture(width, height, IntArray(width * height) { i ->
            val x = i % width
            val y = i / width
            val isStill = still != null && x >= still[0] && y >= still[1] && x < still[2] && y < still[3]
            val taken = if (isStill) 1 else steps
            val grey = (0 until taken).sumOf { step ->
                greys[minOf(y + down * step, height - 1) / side * across + minOf(x + right * step, width - 1) / side]
            } / taken
            (255 shl 24) or (grey shl 16) or (grey shl 8) or grey
        })
    }
}
