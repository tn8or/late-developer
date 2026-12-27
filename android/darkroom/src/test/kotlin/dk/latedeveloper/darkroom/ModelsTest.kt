package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.Box
import dk.latedeveloper.rules.Picture
import kotlin.math.cos
import kotlin.math.ln
import kotlin.math.sin
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlin.test.assertTrue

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
        put(3, 3, 0, 8, 30f, 5f, 10f, 10f, kind = 16, sure = 0.05f)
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

    @Test fun `people and their animals are the subject when there are any`() {
        val other = Thing(Thing.PERSON, Box(0.5, 0.3, 0.1, 0.5), 0.8)
        val scene = Seeing.scene(drawn(4, 3) { _, _ -> 0 }, faces = emptyList(), things = listOf(dog, person, other))
        assertEquals(listOf(person.box, other.box), scene.people)
        assertBox(Box(0.2, 0.2, 0.5, 0.6), scene.subject!!)
    }

    @Test fun `without people it is the largest animal or vehicle, but not a chair`() {
        val chair = Thing(56, Box(0.0, 0.0, 0.9, 0.9), 0.9)
        val scene = Seeing.scene(drawn(4, 3) { _, _ -> 0 }, faces = emptyList(), things = listOf(chair, dog))
        assertBox(dog.box, scene.subject!!)
        assertNull(Seeing.scene(drawn(4, 3) { _, _ -> 0 }, emptyList(), listOf(chair)).subject)
    }

    @Test fun `a screen counts when it fills a good part of the photo and nobody is there with it`() {
        val laptop = Thing(63, Box(0.1, 0.1, 0.8, 0.7), 0.8)
        fun person(box: Box) = Thing(Thing.PERSON, box, 0.8)
        assertTrue(Seeing.isOfScreen(listOf(laptop)))
        assertTrue(Seeing.isOfScreen(listOf(laptop, person(Box(0.3, 0.2, 0.2, 0.4)))), "someone on the screen")
        assertFalse(Seeing.isOfScreen(listOf(laptop, person(Box(0.3, 0.4, 0.4, 0.6)))), "someone in front of it")
        val television = Thing(62, Box(0.3, 0.3, 0.42, 0.5), 0.9)
        assertTrue(Seeing.isOfScreen(listOf(television)), "a fifth of the photo")
        assertFalse(Seeing.isOfScreen(listOf(television.copy(box = Box(0.3, 0.3, 0.36, 0.5)))), "a television in a room")
        assertFalse(Seeing.isOfScreen(listOf(television, person(Box(0.0, 0.4, 0.2, 0.6)))), "someone beside it")
        val cat = Thing(15, Box(0.1, 0.6, 0.3, 0.3), 0.3)
        assertFalse(Seeing.isOfScreen(listOf(television, cat)), "a cat beside it, even if it is a guess")
        assertTrue(Seeing.isOfScreen(listOf(television, cat.copy(box = Box(0.4, 0.4, 0.2, 0.2)))), "a cat on the screen")
        assertFalse(Seeing.isOfScreen(listOf(laptop.copy(sureness = 0.3))), "a guess")
        assertFalse(Seeing.isOfScreen(listOf(Thing(60, Box(0.0, 0.0, 1.0, 1.0), 0.9))), "a table")
    }

    @Test fun `a herd is longer than each of the cows`() {
        fun metres(vararg things: Thing) = Seeing.scene(drawn(4, 3) { _, _ -> 0 }, emptyList(), things.toList()).metres
        val cow = Thing(19, Box(0.1, 0.4, 0.2, 0.2), 0.9)
        assertEquals(2.4, metres(cow)!!, 1e-9)
        assertEquals(9.6, metres(cow, cow.copy(box = Box(0.7, 0.4, 0.2, 0.19)))!!, 1e-9)
        assertEquals(0.4, metres(dog)!!, 1e-9)
        assertNull(metres())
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

    @Test fun `a faint double of an animal is left out, but not something faint beside it`() {
        val rabbit = Thing(16, Box(0.055, 0.4, 0.945, 0.55), 0.9)
        val double = Thing(15, Box(0.014, 0.38, 0.986, 0.58), 0.12)
        val statue = Thing(Thing.PERSON, Box(0.1, 0.05, 0.2, 0.3), 0.12)
        val photo = drawn(300, 400) { _, _ -> 0 }
        val things = Seeing.things(photo) { if (it.width == photo.width) listOf(rabbit, double, statue) else emptyList() }
        assertEquals(setOf(rabbit.box, statue.box), things.map { it.box }.toSet())
        val torn = Seeing.things(photo) {
            if (it.width == photo.width) listOf(rabbit.copy(sureness = 0.3), double.copy(sureness = 0.2)) else emptyList()
        }
        assertEquals(rabbit.box, torn.single().box)
        assertTrue(torn.single().isSure, "a little like two animals is one animal")
        // The second is a double of the first, and overlaps the third too.
        val chain = Seeing.things(photo) {
            if (it.width != photo.width) emptyList()
            else listOf(0.9 to 16, 0.3 to 15, 0.2 to 16).mapIndexed { i, (sureness, kind) -> Thing(kind, Box(0.1 + 0.1 * i, 0.4, 0.4, 0.2), sureness) }
        }
        assertEquals(Box(0.1, 0.4, 0.4, 0.2), chain.single { it.isSure }.box)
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
        val walk = Seeing.scene(drawn(4, 3) { _, _ -> 0 }, emptyList(), listOf(passer, dog))
        assertEquals(listOf(passer.box), walk.people)
        assertBox(dog.box, walk.subject!!)
        assertNull(Seeing.scene(drawn(4, 3) { _, _ -> 0 }, listOf(face), listOf(dog)).subject, "the face may be someone whose body wasn't found")
    }

    @Test fun `a dog comes before a larger car, with every other animal`() {
        val car = Thing(2, Box(0.0, 0.1, 0.6, 0.4), 0.9)
        val bird = Thing(14, Box(0.8, 0.4, 0.05, 0.05), 0.5)
        val scene = Seeing.scene(drawn(4, 3) { _, _ -> 0 }, emptyList(), listOf(car, dog, bird))
        assertBox(Box(0.5, 0.4, 0.35, 0.3), scene.subject!!)
        assertEquals(listOf(car.box), scene.things)
    }

    @Test fun `what is only a little like a person is never cut, but it isn't a person`() {
        val statue = Thing(Thing.PERSON, Box(0.7, 0.1, 0.2, 0.8), 0.2)
        val chair = Thing(56, Box(0.1, 0.1, 0.2, 0.2), 0.9)
        val scene = Seeing.scene(drawn(4, 3) { _, _ -> 0 }, emptyList(), listOf(dog, statue, chair))
        assertEquals(emptyList(), scene.people)
        assertBox(dog.box, scene.subject!!)
        assertEquals(listOf(statue.box), scene.things)
        assertEquals(listOf(statue.box, chair.box), scene.clutter)
    }

    // A tall red dog and a small blue car, as they are in the photo once it is level. The photo leans 9 degrees clockwise.
    private val levelDog = Box(40 / 300.0, 60 / 300.0, 60 / 300.0, 180 / 300.0)
    private val levelCar = Box(200 / 300.0, 100 / 300.0, 30 / 300.0, 30 / 300.0)
    private val leaning = drawn(300, 300) { x, y ->
        val turn = Math.toRadians(9.0)
        val dx = x + 0.5 - 150
        val dy = y + 0.5 - 150
        val levelX = (150 + dx * cos(turn) + dy * sin(turn)) / 300
        val levelY = (150 - dx * sin(turn) + dy * cos(turn)) / 300
        fun Box.holds() = levelX >= this.x && levelX < right && levelY >= this.y && levelY < bottom
        if (levelDog.holds()) 0xFF0000 else if (levelCar.holds()) 0x0000FF else 0
    }

    /** The box around each colour. */
    private fun colours(picture: Picture): List<Thing> = listOf(16 to 16, 2 to 0).mapNotNull { (kind, shift) ->
        val lit = picture.argb.indices.filter { picture.argb[it] shr shift and 255 > 128 }
        if (lit.isEmpty()) return@mapNotNull null
        val left = lit.minOf { it % picture.width }
        val top = lit.minOf { it / picture.width }
        val width = lit.maxOf { it % picture.width } + 1 - left
        val height = lit.maxOf { it / picture.width } + 1 - top
        val across = picture.width.toDouble()
        val down = picture.height.toDouble()
        Thing(kind, Box(left / across, top / down, width / across, height / down), 0.9)
    }

    private val leaningScene = Seeing.scene(leaning, emptyList(), colours(leaning)).copy(horizon = null, upright = 9.0)

    @Test fun `an animal in a photo that leans is found again once the photo is level`() {
        val turned = Seeing.turned(leaning, leaningScene, ::colours)!!
        fun assertNear(expected: Box, actual: Box) {
            for ((e, a) in listOf(expected.x to actual.x, expected.y to actual.y, expected.right to actual.right, expected.bottom to actual.bottom))
                assertEquals(e, a, 0.008)
        }
        assertNear(levelDog, turned.subject!!)
        assertNear(levelCar, turned.things.single())
        assertTrue(turned.subject!!.area < 0.8 * leaningScene.subject!!.area, "the box is closer than in the photo that leans")
    }

    @Test fun `the level photo is looked at with grey all around, where the model's boxes hold still`() {
        val seen = mutableListOf<Picture>()
        Seeing.turned(leaning, leaningScene) { seen += it; colours(it) }
        val first = seen.first()
        assertEquals(leaning.width * 13 / 10, first.width)
        assertEquals(0xFF727272.toInt(), first.argb.first())
        assertEquals(0xFF727272.toInt(), first.argb.last())
    }

    @Test fun `each animal in a level flock is kept, and not only the box around them all`() {
        val flock = listOf(Box(0.2, 0.3, 0.3, 0.4), Box(0.6, 0.3, 0.2, 0.4)).map { Thing(18, it, 0.9) }
        val turned = Seeing.turned(leaning, leaningScene) { if (it.width > leaning.width) flock else emptyList() }!!
        assertEquals(2, turned.things.size)
        assertEquals(turned.subject!!.x, turned.things.minOf { it.x }, 1e-9)
        assertEquals(turned.subject!!.right, turned.things.maxOf { it.right }, 1e-9)
    }

    @Test fun `a photo is only looked at again when it is to be turned, and has an animal and no people`() {
        fun neverLook(picture: Picture): List<Thing> = error("looked at a picture ${picture.width} wide")
        assertNull(Seeing.turned(leaning, leaningScene.copy(upright = null), ::neverLook))
        assertNull(Seeing.turned(leaning, leaningScene.copy(subject = null), ::neverLook))
        assertNull(Seeing.turned(leaning, leaningScene.copy(people = listOf(person.box)), ::neverLook))
        assertNull(Seeing.turned(leaning, leaningScene.copy(faces = listOf(person.box)), ::neverLook))
    }

    @Test fun `an animal that isn't found again, or only a small part of it, is not used`() {
        assertNull(Seeing.turned(leaning, leaningScene) { emptyList() })
        assertNull(Seeing.turned(leaning, leaningScene) { colours(it).filter { thing -> thing.kind == 2 } })
    }
}
