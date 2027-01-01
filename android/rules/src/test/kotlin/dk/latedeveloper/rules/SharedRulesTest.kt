package dk.latedeveloper.rules

import kotlin.math.log2
import kotlin.math.pow
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** The Swift counterpart is SharedRulesTests.swift. */
class SharedRulesTest {
    @Test fun proposals() {
        val expected = Shared.read("proposals.json").mapValues { it.value.number }
        assertEquals(expected, Proposals.all)
    }

    // basics.json

    @Test fun randomNumbers() = Shared.cases("basics.json", "random").forEach { case ->
        val random = SeededRandom(case.number("seed")!!.toLong().toULong())
        case.list("first").forEach { assertEquals(it.text.toULong(16), random.nextBits()) }
    }

    @Test fun calendarDays() = Shared.cases("basics.json", "days").forEach { case ->
        val moment = moment(case.text("at")!!)
        assertEquals(case.number("day")!!.toLong(), moment.day)
        assertEquals(case.at("date")!!.numbers.map { it.toInt() }, moment.date.let { listOf(it.year, it.month, it.day) })
    }

    @Test fun sameWeekInAnEarlierYear() = Shared.cases("basics.json", "sameWeek").forEach { case ->
        assertEquals("$case", case.flag("same"), isSameWeekEarlier(moment(case.text("day")!!), moment(case.text("today")!!)))
    }

    @Test fun ranks() = Shared.cases("basics.json", "ranks").forEach { case ->
        assertEquals(case.at("ranks")!!.numbers, ranks(case.at("scores")!!.numbers))
    }

    @Test fun shakenPhotosSink() = assertEquals(listOf(0.0, 0.375, 0.0), ranks(listOf(0.0, 5.0, 9.0), listOf(0.0, 0.25, 1.0)))

    @Test fun nearDuplicates() = Shared.cases("basics.json", "duplicates").forEach { case ->
        fun photo(key: String) = case.list(key).let { PhotoFacts(key, moment(it[0].text), look = it[1].text.toULongOrNull(16)) }
        assertEquals(case.text("name"), case.flag("same"), photo("a").isNearDuplicate(photo("b")))
    }

    // picking.json

    @Test fun picksOnePhoto() = Shared.cases("picking.json", "single").forEach { case ->
        val pick = Picker.single(photos(case.list("photos")), moment(case.text("now")!!), Taste(), SeededRandom(case.number("seed")!!.toLong().toULong()))
        assertEquals(case.text("name"), case.obj("pick")?.text("id"), pick?.photo)
        assertEquals(case.text("name"), case.obj("pick")?.text("reason"), pick?.reason?.key)
    }

    @Test fun reasonsFitThePhotoAndComeAsOftenAsTheyShould() = Shared.cases("picking.json", "always").forEach { case ->
        val seeds = case.number("seeds")!!.toInt()
        val picks = (1..seeds).map { seed ->
            Picker.single(photos(case.list("photos")), moment(case.text("now")!!), Taste(), SeededRandom(seed.toULong()))!!
        }
        val allowed = case.obj("allowed")!!
        picks.forEach { assertTrue("$it", it.photo in allowed.list(it.reason.key).map { id -> id.text }) }
        case.obj("share")!!.forEach { (reason, range) ->
            val share = picks.count { it.reason.key == reason } / seeds.toDouble()
            assertTrue("$reason $share", share in range.numbers[0]..range.numbers[1])
        }
    }

    @Test fun mixesSeriesAndSinglePhotos() = Shared.cases("picking.json", "next").forEach { case ->
        val name = case.text("name")
        val seeds = case.number("seeds")!!.toInt()
        val library = photos(case.list("photos"))
        val plans = (1..seeds).mapNotNull { Picker.next(library, moment(case.text("now")!!), Taste(), SeededRandom(it.toULong())) }
        val kinds = case.obj("kinds")!!
        assertEquals(name, kinds.keys, plans.map { it.kind.key }.toSet())
        kinds.forEach { (kind, range) ->
            val share = plans.count { it.kind.key == kind } / seeds.toDouble()
            assertTrue("$name: $kind $share", share in range.numbers[0]..range.numbers[1])
        }
        plans.forEach { assertTrue("$name: $it", if (it.kind == Kind.SINGLE) it.photos.size == 1 else it.photos.size >= 3) }
    }

    @Test fun seriesShare() = Shared.cases("picking.json", "seriesShare").forEach { case ->
        assertEquals(case.number("share")!!, Picker.seriesShare(taste(case.obj("weights"))), 1e-9)
    }

    @Test fun learnsFromWhatIsKept() = Shared.cases("picking.json", "learning").forEach { case ->
        val learned = case.list("events").fold(taste(case.obj("start"))) { taste, event ->
            val (key, decision) = (event as JsonArray).map { it.text }
            taste.after(key, kept = decision == "kept")
        }
        val expected = taste(case.obj("weights")).weights
        assertEquals(expected.keys, learned.weights.keys)
        expected.forEach { (key, weight) -> assertEquals(key, weight, learned.weights[key]!!, 1e-9) }
    }

    @Test fun startsFromTheNewPhotos() = Shared.cases("picking.json", "new").forEach { case ->
        val library = photos(case.list("photos"))
        val now = moment(case.text("now")!!)
        val since = moment(case.text("since")!!).seconds
        assertEquals(case.text("name"), case.text("pick"), Picker.new(library, since, now)?.photo)
        val plan = Picker.next(library, now, Taste(), SeededRandom(1uL), since)
        case.text("pick")?.let { assertEquals(listOf(it), plan?.photos) }
    }

    // darkroom-time.json

    @Test fun givesEachFindItsTime() = Shared.cases("darkroom-time.json", "next").forEach { case ->
        val (finds, taken) = finds(case)
        val next = DarkroomTime.next(finds, moment(case.text("now")!!), film(case), waits = { find -> case.list("waits").any { it.text == find.id } }) { taken[it.id] }
        assertEquals(case.text("name"), case.text("next"), next?.suggestion?.id)
        assertEquals(case.text("name"), case.text("opens")?.let { moment(it).seconds }, next?.opens)
        case.text("mood")?.let { assertEquals(case.text("name"), it, next?.mood?.name?.lowercase()) }
    }

    @Test fun hangsTheNextOnesUpToDry() = Shared.cases("darkroom-time.json", "line").forEach { case ->
        val (finds, taken) = finds(case)
        val line = DarkroomTime.line(finds, moment(case.text("now")!!), film(case), waits = { find -> case.list("waits").any { it.text == find.id } }) { taken[it.id] }
        val expected = case.list("line").map { it as JsonObject }
        assertEquals(case.text("name"), expected.map { it.text("id") }, line.map { it.suggestion.id })
        expected.zip(line).forEach { (one, hanging) -> assertEquals(case.text("name"), one.number("clarity")!!, hanging.clarity, 1e-5) }
    }

    private fun film(case: JsonObject) = case.number("film")?.toInt() ?: 0

    @Test fun countsThePhotosOnTheRoll() = Shared.cases("darkroom-time.json", "film").forEach { case ->
        assertEquals(case.text("name"), film(case), DarkroomTime.film(finds(case).first, moment(case.text("now")!!), case.list("photos").map { moment(it.text).seconds }))
    }

    /** A few months with someone who looks in four times a day. */
    @Test fun neitherRushesNorForgetsTheUser() {
        fun finds(photosADay: Int): List<Long> {
            val shown = mutableListOf<Suggestion>()
            fun find(id: Int, now: Long) = Suggestion.new("find-$id", Kind.SINGLE, listOf("$id"), now, "phone")
                .developed("$id", Recipe(balance = Balance.none, style = StyleName.MUTED.style), now)!!
            for (day in 0L until 200) for (hour in listOf(8, 12, 17, 21)) {
                val now = Moment(day * DAY + hour * HOUR)
                val since = shown.lastOrNull()?.shownAt ?: now.seconds
                val film = ((now.seconds - since) * photosADay / DAY).toInt()
                val next = DarkroomTime.next(shown + find(shown.size, now.seconds), now, film) { null }!!
                if (next.opens <= now.seconds) shown += next.suggestion.shown(now.seconds)!!
            }
            return shown.map { it.shownAt!! / DAY }
        }
        for ((photosADay, aWeek) in listOf(0 to 5.5..7.0, 15 to 7.0..9.0, 150 to 13.0..14.0)) {
            val days = finds(photosADay)
            assertTrue("$photosADay: ${days.size * 7 / 200.0}", days.size * 7 / 200.0 in aWeek)
            assertTrue("$photosADay", days.groupingBy { it }.eachCount().values.all { it <= 2 })
            assertTrue("$photosADay", days.zipWithNext { a, b -> b - a }.all { it <= 2 })
        }
    }

    @Test fun knowsWhichPhotosAreNew() = Shared.cases("darkroom-time.json", "newSince").forEach { case ->
        val (finds, taken) = finds(case)
        assertEquals(case.text("name"), case.text("since")?.let { moment(it).seconds }, DarkroomTime.newSince(finds) { taken[it.id] })
    }

    private fun finds(case: JsonObject): Pair<List<Suggestion>, Map<String, Long>> {
        val items = case.list("finds").map { it as JsonObject }
        val finds = items.map { item ->
            val id = item.text("id")!!
            val made = moment(item.text("made")!!).seconds
            val find = Suggestion.new(id, item.text("kind")?.let { Kind.of(it) } ?: Kind.SINGLE, listOf(id), made, "phone")
            if (item.text("state") == "undeveloped") return@map find
            val ready = find.developed(id, Recipe(balance = Balance.none, style = StyleName.MUTED.style), made)!!
            val shown = item.text("shown")?.let { ready.shown(moment(it).seconds)!! } ?: ready
            if (item.text("state") == "rejected") shown.decided(emptySet(), shown.shownAt!!)!! else shown
        }
        return finds to items.associate { it.text("id")!! to moment(it.text("taken")!!).seconds }
    }

    // series.json

    @Test fun findsSeries() = Shared.cases("series.json", "find").forEach { case ->
        val found = SeriesFinder.find(photos(case.list("photos")), moment(case.text("now")!!))
        val expected = case.list("series").map { it as JsonObject }.map { it.text("kind") to it.list("photos").map { id -> id.text } }
        assertEquals(case.text("name"), expected, found.map { it.kind.key to it.photos.map { photo -> photo.id } })
    }

    @Test fun choosesTheSeriesPhotos() = Shared.cases("series.json", "choose").forEach { case ->
        val name = case.text("name")
        val chosen = SeriesFinder.choose(photos(case.list("photos")), likeness(case))?.map { it.id }
        case.number("count")?.let { assertEquals(name, it.toInt(), chosen?.size) }
        if (case.at("includes") == null) {
            assertEquals(name, case.at("chosen")?.let { ids -> (ids as JsonArray).map { it.text } }, chosen)
        } else {
            assertTrue("$name: $chosen", chosen!!.containsAll(case.list("includes").map { it.text }))
            assertTrue("$name: $chosen", case.list("excludes").none { it.text in chosen })
        }
    }

    @Test fun measuresWhatIsAlike() = Shared.cases("series.json", "limit").forEach { case ->
        // One number for each photo, a day and a bit apart.
        val described = case.list("numbers").mapIndexed { i, n -> Moment(i * 90_000L, 0) to floatArrayOf(n.number.toFloat()) }
        val limit = PictureLikeness.limitOf(described)
        assertEquals(case.text("name"), case.number("limit") ?: -1.0, limit ?: -1.0, 1e-4)
    }

    // developing.json

    @Test fun measures() = Shared.cases("developing.json", "measure").forEach { case ->
        val expected = measured(case.obj("measured")!!)
        val actual = Measured.of(case.list("pixels").map { it.colour })
        expected.values.zip(actual.values).forEach { (e, a) -> assertEquals(case.text("name"), e, a, 1e-4) }
    }

    @Test fun choosesAStyle() = Shared.cases("developing.json", "style").forEach { case ->
        val style = StyleName.choose(case.list("measured").map { measured(it as JsonObject) }, case.flag("faces"), taste(case.obj("weights")))
        assertEquals(case.text("name"), case.text("style"), style.key)
    }

    @Test fun choosesStylesForASeries() = Shared.cases("developing.json", "seriesStyles").forEach { case ->
        val measured = case.list("measured").map { measured(it as JsonObject) }
        val styles = StyleName.chooseSeries(measured, case.flag("faces"), taste(case.obj("weights")), case.text("colour")?.let(StyleName::of))
        assertEquals(case.text("name"), case.at("styles")!!.texts, styles.map { it.key })
    }

    @Test fun aSeriesIsOneAnswerForEachStyle() = Shared.cases("buffer.json", "styleAnswers").forEach { case ->
        val answers = Taste.answers(case.list("photos").map { photo -> photo.texts.let { (style, answer) -> style to (answer == "kept") } })
        assertEquals(case.text("name"), case.list("answers").map { it.texts }, answers.map { (style, kept) -> listOf(style, if (kept) "kept" else "rejected") })
    }

    @Test fun balances() = Shared.cases("developing.json", "balance").forEach { case ->
        val actual = Balance.of(measured(case.obj("measured")!!), case.list("faces").map { it.number }, style(case.text("style")))
        assertSameJson(case.text("name")!!, case.obj("balance"), RecipeJson.json.encodeToJsonElement(Balance.serializer(), actual))
    }

    @Test fun measuresTheLightOfAFace() = Shared.cases("developing.json", "faceLight").forEach { case ->
        val (width, height) = case.list("size").map { it.number.toInt() }
        val picture = Picture(width, height, case.list("greys").map { it.number.toInt() * 0x010101 or (0xff shl 24) }.toIntArray())
        assertEquals(case.text("name"), case.number("light")!!, picture.lightOfFace(case.at("face")!!.box), 1e-9)
    }

    /** Half a stop in the original's light, whatever the colour of the skin and however dark the photo. */
    @Test fun noFaceIsLiftedMoreThanHalfAStop() = Shared.cases("developing.json", "balance").forEach { case ->
        for ((step, style) in (1..25).flatMap { step -> StyleName.entries.map { step to it.style } }) {
            val face = step * 0.04
            val balance = Balance.of(measured(case.obj("measured")!!), listOf(face), style).copy(red = 1.0, blue = 1.0)
            val grey = (face * 255).toInt()
            val after = Developer(balance, style).develop(Colour(grey, grey, grey)).green / 255.0
            assertTrue("${case.text("name")} ${style.name} $face $after", toLight(after) <= toLight(face) * 2.0.pow(0.5) + 0.01)
        }
    }

    /** Not even in front of a bright window, where the photo comes down and the curve makes what is dark darker. */
    @Test fun noDarkFaceGetsDarker() = Shared.cases("developing.json", "balance").forEach { case ->
        for ((step, style) in (1..10).flatMap { step -> StyleName.entries.map { step to it.style } }) {
            val face = step * 0.04
            val balance = Balance.of(measured(case.obj("measured")!!), listOf(face), style).copy(red = 1.0, blue = 1.0)
            val after = DoubleArray(3)
            Developer(balance, style).develop(face, face, face, extraStops = 0.0, out = after)
            assertTrue("${case.text("name")} ${style.name} $face ${after[1]}", after[1] >= face - 1e-3)
        }
    }

    /** The styles' curves make light faces lighter and dark ones darker, so the limit must take them into account. */
    @Test fun darkAndLightFacesAreLiftedAlikeInADarkPhoto() {
        val dark = measured(Shared.cases("developing.json", "balance").first { it.text("name") == "dark skin in a dark photo stays dark" }.obj("measured")!!)
        for (style in StyleName.entries.map { it.style }) for (step in 3..12) {
            val face = step * 0.05
            val after = DoubleArray(3)
            Developer(Balance.of(dark, listOf(face), style), style).develop(face, face, face, extraStops = 0.0, out = after)
            assertEquals("${style.name} $face", 0.5, log2(toLight(after[1]) / toLight(face)), 0.01)
        }
    }

    @Test fun developsColours() = Shared.cases("developing.json", "colours").forEach { case ->
        val recipe = case.obj("recipe")!!
        val developer = Developer(
            RecipeJson.json.decodeFromJsonElement(Balance.serializer(), recipe.obj("balance")!!),
            RecipeJson.json.decodeFromJsonElement(Style.serializer(), recipe.obj("style")!!),
        )
        case.list("in").zip(case.list("out")).forEach { (from, to) ->
            assertColour("${case.text("name")} $from", to.colour, developer.develop(from.colour))
        }
    }

    @Test fun stylesLookTheSame() {
        val write = System.getenv("SHARED_TESTS_WRITE") == "1"
        val outputs = Shared.cases("developing.json", "styles").associate { case ->
            val name = case.text("name")!!
            val developer = Developer(Balance.none, StyleName.of(name)!!.style)
            val out = case.list("in").map { developer.develop(it.colour) }
            if (!write) {
                assertEquals("$name has expected colours", case.list("in").size, case.list("out").size)
                case.list("out").zip(out).forEach { (e, a) -> assertColour(name, e.colour, a) }
            }
            name to out.joinToString(",") { "[${it.red},${it.green},${it.blue}]" }
        }
        if (write) fillIn("developing.json", "out", outputs)
    }

    /** Sets [key], last on the line of each case marked "from": "kotlin", and leaves the rest of the file as it was written. */
    private fun fillIn(name: String, key: String, results: Map<String, String>) {
        val file = Shared.file(name)
        file.writeText(file.readLines().joinToString("\n", postfix = "\n") { line ->
            val case = results.keys.firstOrNull { line.contains("{\"name\": \"$it\", \"from\": \"kotlin\"") } ?: return@joinToString line
            val end = line.substring(line.trimEnd(',').length)
            line.trimEnd(',').removeSuffix("}").substringBefore(", \"$key\": [") + ", \"$key\": [${results[case]}]}" + end
        })
    }

    // pictures.json

    @Test fun drawsTheSamePicture() {
        val write = System.getenv("SHARED_TESTS_WRITE") == "1"
        val filled = mutableMapOf<String, String>()
        Shared.cases("pictures.json", "pictures").forEach { case ->
            val name = case.text("name")!!
            val (width, height) = case.at("size")!!.numbers.map { it.toInt() }
            val stripes = case.number("stripes")?.toInt()
            val neutral = Style("neutral", listOf(0.0, 0.25, 0.5, 0.75, 1.0), 1.0, 0.0)
            val renderer = Renderer(picture(width, height, stripes), Recipe(
                balance = case.obj("balance")?.let { RecipeJson.json.decodeFromJsonElement(Balance.serializer(), it) } ?: Balance.none,
                style = StyleName.of(case.text("style")!!)?.style ?: neutral,
                crop = case.obj("crop")?.let { RecipeJson.json.decodeFromJsonElement(Crop.serializer(), it) },
                touch = case.obj("touch")?.let { RecipeJson.json.decodeFromJsonElement(Touch.serializer(), it) },
            ), depth(case))
            val result = renderer.picture()
            assertArrayEquals("$name in strips", result.argb, renderer.rows(0, 10) + renderer.rows(10, renderer.height))
            assertEquals(name, case.at("out")!!.numbers.map { it.toInt() }, listOf(result.width, result.height))
            fun colour(x: Int, y: Int) = result.argb[y * result.width + x].let { Colour(it shr 16 and 255, it shr 8 and 255, it and 255) }
            if (write && case.text("from") == "kotlin") {
                filled[name] = (0..4).flatMap { row -> (0..4).map { it * (result.width - 1) / 4 to row * (result.height - 1) / 4 } }
                    .joinToString(", ") { (x, y) -> colour(x, y).let { "[$x, $y, [${it.red}, ${it.green}, ${it.blue}]]" } }
                return@forEach
            }
            assertTrue("$name has samples", case.list("samples").isNotEmpty())
            case.list("samples").forEach { sample ->
                val (x, y, expected) = sample as JsonArray
                assertColour("$name $sample", expected.colour, colour(x.number.toInt(), y.number.toInt()), within = 2)
            }
        }
        if (write) fillIn("pictures.json", "samples", filled)
    }

    /** Nearly all are within 2. A few strong colours, one in 7,000, are 3 or 4 off where they begin to give way. */
    @Test fun theColourTableIsCloseToTheExactColours() {
        val random = SeededRandom(1uL)
        // A dark photo, and the haziest a photo can be. Haze that thick leaves no more shadows than this.
        val balances = listOf(
            Balance(0.5, 0.6, 0.95, 1.0, 1.05), Balance(0.5, 0.36, 0.95, 1.0, 1.05, haze = 0.08, colour = 1.35),
            Balance(0.5, 0.6, 0.95, 1.0, 1.05, colour = 1.35, skin = 1.0),
        )
        for (style in StyleName.entries) for (balance in balances) {
            val developer = Developer(balance, style.style)
            val table = ColourTable(developer)
            repeat(5_000) {
                val colour = Colour(random.nextIndex(256), random.nextIndex(256), random.nextIndex(256))
                val argb = table.at(colour.red.toDouble(), colour.green.toDouble(), colour.blue.toDouble())
                assertColour("$style $colour", developer.develop(colour), Colour(argb shr 16 and 255, argb shr 8 and 255, argb and 255), within = 4)
            }
        }
    }

    // cropping.json

    @Test fun crops() = Shared.cases("cropping.json", "crop").forEach { case ->
        val name = case.text("name")!!
        val crop = Cropper.choose(scene(case), case.obj("turned")?.let(::scene))
        val area = case.at("area")?.numbers
        assertSameJson(name, case.obj("crop"), crop?.let { RecipeJson.json.encodeToJsonElement(Crop.serializer(), it) })
        if (area == null) return@forEach
        assertNotNull(name, crop)
        val frame = Box(crop!!.x, crop.y, crop.width, crop.height)
        assertTrue("$name: $crop", frame.area in area[0]..area[1])
        assertEquals("$name keeps its shape", crop.width, crop.height, 1e-3)
        case.list("contains").forEach { assertTrue("$name: $crop", frame.contains(it.box)) }
        case.list("excludes").forEach { assertFalse("$name: $crop", frame.overlaps(it.box)) }
    }

    @Test fun knowsWhereEachPointComesFrom() = Shared.cases("cropping.json", "source").forEach { case ->
        val size = case.at("size")!!.numbers
        val crop = case.obj("crop")?.let { RecipeJson.json.decodeFromJsonElement(Crop.serializer(), it) }
        val touch = case.obj("touch")?.let { RecipeJson.json.decodeFromJsonElement(Touch.serializer(), it) }
        val geometry = Geometry(size[0], size[1], crop, touch)
        case.list("points").forEach { pair ->
            val (from, to) = (pair as JsonArray).map { it.numbers }
            val source = geometry.source(Point(from[0], from[1]))
            assertEquals("${case.text("name")} $from", to[0], source.x, 1e-4)
            assertEquals("${case.text("name")} $from", to[1], source.y, 1e-4)
        }
    }

    @Test fun lightFadesOutFromTheSubject() = Shared.cases("cropping.json", "light").forEach { case ->
        val size = case.at("size")!!.numbers
        val touch = RecipeJson.json.decodeFromJsonElement(Touch.serializer(), case.obj("touch")!!)
        val geometry = Geometry(size[0], size[1], null, touch)
        case.list("stops").forEach { pair ->
            val (point, stops) = pair as JsonArray
            assertEquals("$point", stops.number, geometry.extraStops(Point(point.numbers[0], point.numbers[1])), 1e-4)
        }
    }

    // level.json

    @Test fun findsHowMuchAPhotoLeans() = Shared.cases("level.json", "level").forEach { case ->
        val lean = Level.of(drawing(case))
        val expected = case.number("lean")
        if (expected == null) assertNull("${case.text("name")}: $lean", lean)
        else assertEquals(case.text("name"), expected, lean ?: 99.0, 0.01)
    }

    // standouts.json

    @Test fun findsWhatStandsOutFromTheGround() = Shared.cases("standouts.json", "standouts").forEach { case ->
        val (width, height) = case.at("size")!!.numbers.map { it.toInt() }
        fun pack(colour: List<Double>) = (255 shl 24) or (colour[0].toInt() shl 16) or (colour[1].toInt() shl 8) or colour[2].toInt()
        val pixels = IntArray(width * height) { pack(case.at("ground")!!.numbers) }
        for (rect in case.list("rects").map { it.numbers }) {
            val (left, top, across, down) = rect.map { it.toInt() }
            for (y in top until top + down) for (x in left until left + across) pixels[y * width + x] = pack(rect.drop(4))
        }
        val found = Standouts.of(Picture(width, height, pixels))
        assertEquals("${case.text("name")} $found", case.list("boxes").size, found.size)
        case.list("boxes").zip(found).forEach { (expected, box) ->
            expected.numbers.zip(listOf(box.x, box.y, box.width, box.height)).forEach { (e, a) -> assertEquals(case.text("name"), e, a, 1e-6) }
        }
    }

    // touches.json

    @Test fun givesATouchOnlyWhereItSuits() {
        val wrong = Shared.cases("touches.json", "choose").mapNotNull { case ->
            val touch = Touch.choose(scene(case), picture(160, 120, case.number("stripes")?.toInt()), depth(case))
            val actual = touch?.let { RecipeJson.json.encodeToJsonElement(Touch.serializer(), it) }
            runCatching { assertSameJson(case.text("name")!!, case.obj("touch"), actual) }.exceptionOrNull()?.let { "${it.message}: $actual" }
        }
        assertEquals("", wrong.joinToString("\n"))
    }

    @Test fun aFlatAnswerIsNoDepth() = assertNull(Depth.of(2, 1, floatArrayOf(0f, 0f)))

    // recipes.json

    @Test fun storesAndReadsSuggestions() = Shared.cases("recipes.json", "roundTrip").forEach { stored ->
        val read = RecipeJson.decode(stored.toString())
        assertSameJson("stored", stored, Json.parseToJsonElement(RecipeJson.encode(read!!)))
    }

    @Test fun readsRecipesFromBeforeHazeAndColour() = Shared.read("recipes.json").let { file ->
        val read = RecipeJson.json.decodeFromJsonElement(Balance.serializer(), file.obj("olderBalance")!!)
        assertSameJson("older", file.obj("olderBalanceRead"), RecipeJson.json.encodeToJsonElement(Balance.serializer(), read))
    }

    @Test fun readsPastFieldsItDoesNotKnow() =
        assertEquals("c3", RecipeJson.decode(Shared.read("recipes.json").obj("newerField").toString())?.id)

    @Test fun leavesNewerVersionsAlone() =
        assertNull(RecipeJson.decode(Shared.read("recipes.json").obj("tooNew").toString()))

    // buffer.json

    @Test fun suggestionsMoveOnlyWhereTheyMay() = Shared.cases("buffer.json", "steps").forEach { case ->
        val name = case.text("name")!!
        val ids = (1..case.number("photos")!!.toInt()).map { "p$it" }
        val crop = Crop(0.1, 0.1, 0.8, 0.8, 0.0)
        val recipe = Recipe(balance = Balance.none, style = StyleName.MUTED.style, crop = crop)
        var item = Suggestion.new("id", if (ids.size == 1) Kind.SINGLE else Kind.TRIP, ids, now = 0, device = "test")
        case.list("steps").forEach { step ->
            val (action, day, state) = step as JsonArray
            val now = day.number.toLong() * 86_400
            val (verb, names) = action.text.split(":").let { it[0] to it.getOrNull(1)?.split(",")?.filter(String::isNotEmpty) }
            val next = when (verb) {
                "develop" -> (names ?: ids).fold(item as Suggestion?) { it, id -> it?.developed(id, recipe, now) }
                "show" -> item.shown(now)
                "keep" -> item.decided(names!!.toSet(), now)
                "keepSoFar" -> item.keeping(names!!.toSet(), now)
                "saved" -> item.saved(now)
                "undo" -> item.undone(now)
                "expire" -> item.expired(now)
                "uncrop" -> item.cropped(names!!.single(), null, now)
                "crop" -> item.cropped(names!!.single(), crop, now)
                else -> error(verb)
            }
            assertEquals("$name: $step", (state as JsonPrimitive).takeIf { it.isString }?.content, next?.state?.key)
            if (next != null) {
                item = next
                assertEquals("$name: $step", now, item.changedAt)
            }
        }
        case.at("kept")?.let { assertEquals(name, it.texts, item.photos.filter { p -> p.kept == true }.map { p -> p.photo }) }
        case.at("recipes")?.let { assertEquals(name, it.texts, item.photos.filter { p -> p.recipe != null }.map { p -> p.photo }) }
        case.at("cropped")?.let { assertEquals(name, it.texts, item.photos.filter { p -> p.recipe?.crop != null }.map { p -> p.photo }) }
        case.at("left")?.let { assertEquals(name, it.texts, item.photos.map { p -> p.photo }) }
    }

    private val JsonElement.texts get() = (this as JsonArray).map { it.text }

    @Test fun suggestsAgainOnlyWhenNobodyAnswered() = Shared.cases("buffer.json", "suggestAgain").forEach { case ->
        val item = Suggestion.new("id", Kind.SINGLE, listOf("p"), now = 0, device = "test").copy(state = State.of(case.text("state")!!)!!, decidedAt = 0)
        assertEquals("$case", case.flag("again"), item.maySuggestAgain(case.number("days")!!.toLong() * 86_400))
    }

    @Test fun roomInTheBuffer() = Shared.read("buffer.json").list("room").forEach { pair ->
        val (waiting, room) = pair as JsonArray
        val item = Suggestion.new("id", Kind.SINGLE, listOf("p"), now = 0, device = "test")
        assertEquals("$pair", room.text == "true", Suggestion.hasRoom(List(waiting.number.toInt()) { item } + item.copy(state = State.SHOWN) + item.copy(kind = Kind.ASKED)))
    }

    @Test fun learnsOnlyTheStyleFromWhatTheUserPicked() = Shared.cases("buffer.json", "learns").forEach { case ->
        assertEquals("$case", case.at("keys")!!.texts, Taste.keys(Kind.of(case.text("kind")!!)!!, case.text("style"), case.text("reason")))
    }

    // telling.json

    @Test fun notifiesAtMostOnceADayAndNeverAtNight() = Shared.cases("telling.json", "notify").forEach { case ->
        val time = Notifier.time(moment(case.text("now")!!), case.text("last")?.let { moment(it).seconds }, case.flag("ready"))
        assertEquals(case.text("name"), case.text("at")?.let { moment(it).seconds }, time)
    }

    private val languages = listOf(Language.ENGLISH to "text", Language.DANISH to "danish")

    @Test fun saysWhatItFound() = Shared.cases("telling.json", "found").forEach { case ->
        for ((language, expected) in languages) assertEquals(case.text(expected)!!, Caption.found(
            Kind.of(case.text("kind")!!)!!, moment(case.text("taken")!!), moment(case.text("now")!!),
            case.number("count")!!.toInt(), case.text("place"), case.list("people").mapNotNull { it.text }, language, stays = case.flag("stays"),
        ))
    }

    @Test fun saysHowManyAreReady() = Shared.read("telling.json").list("ready").forEach { pair ->
        val (count, english, danish) = pair as JsonArray
        assertEquals(english.text, Caption.ready(count.number.toInt(), Language.ENGLISH))
        assertEquals(danish.text, Caption.ready(count.number.toInt(), Language.DANISH))
    }
}
