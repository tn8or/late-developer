package dk.latedeveloper.rules

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.double
import org.junit.Assert.assertEquals
import org.junit.Assert.fail
import java.io.File
import java.time.OffsetDateTime
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin

/** The data in shared-tests/, which the Swift tests check too. */
object Shared {
    fun file(name: String) = File(System.getProperty("sharedTests"), name)
    fun read(name: String): JsonObject = Json.parseToJsonElement(file(name).readText()) as JsonObject
    fun cases(name: String, key: String): List<JsonObject> = read(name).list(key).map { it as JsonObject }
}

fun JsonObject.at(key: String): JsonElement? = this[key]?.takeIf { it !is JsonNull }
fun JsonObject.list(key: String): List<JsonElement> = (at(key) as JsonArray?).orEmpty()
fun JsonObject.obj(key: String): JsonObject? = at(key) as JsonObject?
fun JsonObject.text(key: String): String? = (at(key) as JsonPrimitive?)?.contentOrNull
fun JsonObject.number(key: String): Double? = (at(key) as JsonPrimitive?)?.double
fun JsonObject.flag(key: String): Boolean = (at(key) as JsonPrimitive?)?.booleanOrNull ?: false
val JsonElement.text: String get() = (this as JsonPrimitive).content
val JsonElement.number: Double get() = (this as JsonPrimitive).double
val JsonElement.numbers: List<Double> get() = (this as JsonArray).map { it.number }
val JsonElement.box: Box get() = numbers.let { Box(it[0], it[1], it[2], it[3]) }
val JsonElement.colour: Colour get() = numbers.let { Colour(it[0].toInt(), it[1].toInt(), it[2].toInt()) }

fun moment(text: String): Moment = OffsetDateTime.parse(text).let { Moment(it.toEpochSecond(), it.offset.totalSeconds) }

fun photos(items: List<JsonElement>): List<PhotoFacts> = items.flatMap { element ->
    val item = element as JsonObject
    val start = moment(item.text("at")!!)
    val place = item.at("place")?.numbers
    val flags = item.list("flags").map { it.text }
    val repeat = item.obj("repeat")
    List(repeat?.number("count")?.toInt() ?: 1) { i ->
        PhotoFacts(
            id = item.text("id")!! + if (repeat == null) "" else "-${i + 1}",
            taken = start.copy(seconds = start.seconds + i * (repeat?.number("every")?.toLong() ?: 0)),
            latitude = place?.get(0),
            longitude = place?.get(1),
            rank = item.number("rank") ?: 0.5,
            look = item.text("look")?.toULong(16),
            camera = item.text("camera"),
            faces = item.at("faces")?.numbers.orEmpty(),
            isScreenshot = "screenshot" in flags,
            isDocument = "document" in flags,
            isUnavailable = "unavailable" in flags,
            wasInSeries = "inSeries" in flags,
            mayJoinSeries = "shownAlone" in flags,
            isSeen = "unseen" !in flags,
        )
    }
}

/** Null if the case has no `limit`. */
fun likeness(case: JsonObject): PictureLikeness? {
    val limit = case.number("limit") ?: return null
    val described = case.list("photos").map { it as JsonObject }
    return PictureLikeness(described.associate { it.text("id")!! to it.at("description")!!.numbers.map { n -> n.toFloat() }.toFloatArray() }, limit)
}

/** By name. The one that changes nothing if there is none. */
fun style(name: String?): Style = StyleName.entries.find { it.key == name }?.style ?: Style.none

fun measured(o: JsonObject) = Measured(
    o.number("p5")!!, o.number("p25")!!, o.number("p50")!!, o.number("p95")!!,
    o.number("saturation")!!, o.number("red")!!, o.number("green")!!, o.number("blue")!!,
)

fun taste(o: JsonObject?) = Taste(o.orEmpty().mapValues { it.value.number })

fun scene(o: JsonObject): Scene {
    val size = o.at("size")?.numbers ?: listOf(4000.0, 3000.0)
    return Scene(
        width = size[0], height = size[1], horizon = o.number("horizon"), subject = o.at("subject")?.box,
        people = o.list("people").map { it.box }, faces = o.list("faces").map { it.box },
        upright = o.number("upright"), things = o.list("things").map { it.box }, clutter = o.list("clutter").map { it.box },
        metres = o.number("metres"), isExact = o.number("exact") == 1.0,
    )
}

/** A grey picture with bars, each [x, y, length, thickness, degrees from upright, grey], with soft edges. */
fun drawing(o: JsonObject): Picture {
    val (width, height) = o.at("size")!!.numbers.map { it.toInt() }
    val grey = DoubleArray(width * height) { o.number("grey")!! }
    for (bar in o.list("bars")) {
        val (x, y, length, thickness, lean) = bar.numbers
        val alongX = sin(lean * PI / 180)
        val alongY = -cos(lean * PI / 180)
        for (i in grey.indices) {
            val dx = i % width + 0.5 - x
            val dy = i / width + 0.5 - y
            val cover = (length / 2 - abs(dx * alongX + dy * alongY) + 0.5).coerceIn(0.0, 1.0) *
                (thickness / 2 - abs(dx * alongY - dy * alongX) + 0.5).coerceIn(0.0, 1.0)
            grey[i] += (bar.numbers[5] - grey[i]) * cover
        }
    }
    return Picture(width, height, IntArray(width * height) { (grey[it] + 0.5).toInt().let { g -> (255 shl 24) or (g shl 16) or (g shl 8) or g } })
}

/** The picture that pictures.json describes. */
fun picture(width: Int, height: Int, stripes: Int?) = Picture(width, height, IntArray(width * height) { i ->
    val dark = stripes != null && i % width / stripes % 2 == 1
    val red = (i % width) * 255 / (width - 1) * (if (dark) 3 else 4) / 4
    val green = (i / width) * 255 / (height - 1) * (if (dark) 3 else 4) / 4
    (255 shl 24) or (red shl 16) or (green shl 8) or 128
})

/** The depth that touches.json describes, if the case has one. */
fun depth(o: JsonObject): Depth? {
    val (top, bottom) = o.at("ground")?.numbers ?: return null
    val thing = o.obj("thing")
    val box = thing?.at("box")?.box
    val near = thing?.at("near")?.numbers
    return Depth(80, 60, FloatArray(80 * 60) { i ->
        val x = (i % 80 + 0.5) / 80
        val y = (i / 80 + 0.5) / 60
        val away = if (box == null) 1.0 else ((x - box.x) / box.width * 2 - 1).let { it * it } + ((y - box.y) / box.height * 2 - 1).let { it * it }
        (if (near == null || away >= 1) top + (bottom - top) * y else near[1] + (near[0] - near[1]) * away).toFloat()
    })
}

/** Same structure and text, and numbers within 0.0001. */
fun assertSameJson(message: String, expected: JsonElement?, actual: JsonElement?) {
    when {
        expected is JsonObject && actual is JsonObject -> {
            assertEquals("$message: keys", expected.keys, actual.keys)
            expected.forEach { (key, value) -> assertSameJson("$message.$key", value, actual[key]) }
        }
        expected is JsonArray && actual is JsonArray -> {
            assertEquals("$message: length", expected.size, actual.size)
            expected.forEachIndexed { i, value -> assertSameJson("$message[$i]", value, actual[i]) }
        }
        expected is JsonPrimitive && actual is JsonPrimitive && !expected.isString && expected.booleanOrNull == null && expected !is JsonNull ->
            assertEquals(message, expected.double, actual.double, 1e-4)
        expected != actual -> fail("$message: expected $expected but was $actual")
    }
}

fun assertColour(message: String, expected: Colour, actual: Colour, within: Int = 1) {
    val near = listOf(expected.red - actual.red, expected.green - actual.green, expected.blue - actual.blue).all { it in -within..within }
    if (!near) fail("$message: expected $expected but was $actual")
}
