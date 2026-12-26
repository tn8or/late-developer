package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.Box
import dk.latedeveloper.rules.Picture
import kotlin.math.ln
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull

class ModelsTest {
    private fun assertBox(expected: Box, actual: Box) {
        for ((e, a) in listOf(expected.x to actual.x, expected.y to actual.y, expected.width to actual.width, expected.height to actual.height))
            assertEquals(e, a, 0.002)
    }

    @Test fun `a photo is fitted into the model's square and padded below`() {
        val fitted = Letterbox.fit(drawn(400, 200) { x, _ -> grey(if (x < 200) 0 else 200) }, 100, padding = 114)
        assertEquals(50, fitted.usedHeight)
        assertEquals(grey(0), fitted.square.argb[10 * 100 + 10])
        assertEquals(grey(200), fitted.square.argb[10 * 100 + 90])
        assertEquals(grey(114), fitted.square.argb[80 * 100 + 10])
    }

    @Test fun `faces are read out of YuNet's grids and overlaps are removed`() {
        val out = YuNet.outputSizes.map { FloatArray(it) }
        // Stride 16 is the second grid, 40 by 40. The face is 64 wide and 80 high with its middle at (330, 170).
        for ((column, sureness) in listOf(20 to 0.9f, 21 to 0.8f)) {
            val cell = 10 * 40 + column
            out[1][cell] = sureness
            out[4][cell] = sureness
            out[7][cell * 4] = (330f / 16) - column
            out[7][cell * 4 + 1] = (170f / 16) - 10
            out[7][cell * 4 + 2] = ln(64f / 16)
            out[7][cell * 4 + 3] = ln(80f / 16)
        }
        val fitted = Letterbox.fit(drawn(1280, 640) { _, _ -> 0 }, 640, 0)
        val faces = YuNet.faces(out, fitted)
        assertEquals(1, faces.size)
        assertBox(Box((330 - 32) / 640.0, (170 - 40) / 320.0, 64 / 640.0, 80 / 320.0), faces.single())
    }

    @Test fun `YuNet answers of the wrong shape are refused`() {
        val fitted = Letterbox.fit(drawn(64, 64) { _, _ -> 0 }, 640, 0)
        assertFailsWith<IllegalArgumentException> { YuNet.faces(YuNet.outputSizes.reversed().map { FloatArray(it) }, fitted) }
    }

    @Test fun `a person and a dog are read out of YOLOX's answer`() {
        val out = FloatArray(3549 * 85)
        fun put(cell: Int, column: Int, row: Int, stride: Int, x: Float, y: Float, w: Float, h: Float, kind: Int, sure: Float) {
            val at = cell * 85
            out[at] = x / stride - column; out[at + 1] = y / stride - row
            out[at + 2] = ln(w / stride); out[at + 3] = ln(h / stride)
            out[at + 4] = sure; out[at + 5 + kind] = 1f
        }
        put(52 * 52 + 5 * 26 + 6, 6, 5, 16, 100f, 90f, 40f, 120f, kind = 0, sure = 0.9f)
        put(52 * 52 + 26 * 26 + 6 * 13 + 9, 9, 6, 32, 300f, 200f, 90f, 60f, kind = 16, sure = 0.7f)
        put(3, 3, 0, 8, 30f, 5f, 10f, 10f, kind = 16, sure = 0.1f)
        val things = Yolox.things(out, Letterbox.fit(drawn(416, 312) { _, _ -> 0 }, 416, 114))
        assertEquals(listOf(Thing.PERSON, 16), things.map { it.kind })
        assertBox(Box(80 / 416.0, 30 / 312.0, 40 / 416.0, 120 / 312.0), things[0].box)
        assertBox(Box(255 / 416.0, 170 / 312.0, 90 / 416.0, 60 / 312.0), things[1].box)
    }

    @Test fun `the score is the mean of NIMA's ten shares`() {
        assertEquals(10.0, Nima.score(FloatArray(10).also { it[9] = 1f }), 1e-6)
        assertEquals(5.5, Nima.score(FloatArray(10) { 0.1f }), 1e-5)
    }

    private val dog = Thing(16, Box(0.5, 0.5, 0.2, 0.2), 0.8)
    private val person = Thing(Thing.PERSON, Box(0.2, 0.2, 0.2, 0.6), 0.8)

    @Test fun `people are the subject when there are any`() {
        val other = Thing(Thing.PERSON, Box(0.5, 0.3, 0.1, 0.5), 0.8)
        val scene = Seeing.scene(drawn(4, 3) { _, _ -> 0 }, faces = emptyList(), things = listOf(dog, person, other))
        assertEquals(listOf(person.box, other.box), scene.people)
        assertBox(Box(0.2, 0.2, 0.4, 0.6), scene.subject!!)
    }

    @Test fun `without people it is the largest animal or vehicle, but not a chair`() {
        val chair = Thing(56, Box(0.0, 0.0, 0.9, 0.9), 0.9)
        val scene = Seeing.scene(drawn(4, 3) { _, _ -> 0 }, faces = emptyList(), things = listOf(chair, dog))
        assertBox(dog.box, scene.subject!!)
        assertNull(Seeing.scene(drawn(4, 3) { _, _ -> 0 }, emptyList(), listOf(chair)).subject)
    }

    @Test fun `a small animal is found by looking closer at a corner`() {
        val photo = drawn(300, 300) { x, y -> if (x in 200 until 220 && y in 100 until 120) 0xFFFFFF else 0 }
        // Sees white animals, but only when they are at least a twelfth of the width.
        fun look(picture: Picture): List<Thing> {
            val white = picture.argb.indices.filter { picture.argb[it] and 255 > 128 }
            if (white.isEmpty()) return emptyList()
            val left = white.minOf { it % picture.width }
            val top = white.minOf { it / picture.width }
            val width = white.maxOf { it % picture.width } + 1 - left
            val height = white.maxOf { it / picture.width } + 1 - top
            if (width * 12 < picture.width) return emptyList()
            return listOf(Thing(21, Box(left / picture.width.toDouble(), top / picture.height.toDouble(), width / picture.width.toDouble(), height / picture.height.toDouble()), 0.9))
        }
        val found = Seeing.things(photo, ::look).single()
        assertBox(Box(200 / 300.0, 100 / 300.0, 20 / 300.0, 20 / 300.0), found.box)
        assertBox(found.box, Seeing.scene(photo, emptyList(), listOf(found)).subject!!)
        assertNull(Seeing.scene(photo, emptyList(), listOf(found.copy(sureness = 0.5))).subject)
        assertNull(Seeing.scene(photo, emptyList(), listOf(found.copy(kind = 2))).subject, "a car far away")
    }

    @Test fun `faces alone and people far away are kept whole, but not cropped to`() {
        val face = Box(0.4, 0.4, 0.1, 0.1)
        val painting = Seeing.scene(drawn(4, 3) { _, _ -> 0 }, listOf(face), emptyList())
        assertEquals(listOf(face), painting.faces)
        assertNull(painting.subject)
        val passer = Thing(Thing.PERSON, Box(0.7, 0.6, 0.05, 0.2), 0.8)
        val street = Seeing.scene(drawn(4, 3) { _, _ -> 0 }, emptyList(), listOf(passer))
        assertEquals(listOf(passer.box), street.people)
        assertNull(street.subject)
    }
}
