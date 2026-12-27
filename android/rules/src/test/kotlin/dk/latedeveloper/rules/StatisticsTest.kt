package dk.latedeveloper.rules

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.encodeToJsonElement
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** The Swift counterpart is StatisticsTests.swift. */
class StatisticsTest {
    private val edit = Edit("warm", Edit.Light.SOME, Edit.Colour.LITTLE, Edit.Crop.UNDONE, series = false, kept = true)
    private val json = RecipeJson.json

    private fun cases(key: String) = Shared.cases("statistics.json", key)
    private fun JsonObject.texts(key: String) = list(key).mapTo(HashSet()) { it.text }

    @Test fun roundsOffTheEdits() {
        cases("light").forEach { assertEquals("$it", it.text("light"), Edit.Light.of(Balance(it.number("exposure")!!, it.number("shadows")!!, 1.0, 1.0, 1.0)).key) }
        cases("colour").forEach { assertEquals("$it", it.text("colour"), Edit.Colour.of(Balance(0.0, 0.0, it.number("red")!!, 1.0, it.number("blue")!!, colour = it.number("broughtOut")!!)).key) }
        cases("crop").forEach { case ->
            val crop = case.at("size")?.numbers?.let { Crop(0.0, 0.0, it[0], it[1], 0.0) }
            assertEquals("$case", case.text("crop"), Edit.Crop.of(crop, case.flag("undone")).key)
        }
    }

    @Test fun countsWhatWasDecided() = cases("decided").forEach { case ->
        val ids = (1..case.number("photos")!!.toInt()).map { "p$it" }
        val recipe = Recipe(balance = Balance.none, style = StyleName.MUTED.style)
        val waiting = ids.fold(Suggestion.new("id", Kind.of(case.text("kind")!!)!!, ids, now = 0, device = "test")) { it, id -> it.developed(id, recipe, 0)!! }
        val keep = case.texts("keep")
        val uncropped = case.texts("undone")
        assertTrue("not shown yet", Edit.decided(waiting, keep, uncropped).isEmpty())
        val expected = case.list("edits").map { edit ->
            val (crop, series, kept) = (edit as JsonArray).map { it.text }
            Edit("muted", Edit.Light.LITTLE, Edit.Colour.LITTLE, Edit.Crop.entries.first { it.key == crop }, series == "true", kept == "true")
        }
        assertEquals(case.text("name"), expected, Edit.decided(waiting.shown(0)!!, keep, uncropped))
    }

    @Test fun asksOnce() = cases("ask").forEach { case ->
        val statistics = if (case.at("choice") == null) Statistics() else Statistics().choosing(case.flag("choice"))
        assertEquals("$case", case.flag("ask"), statistics.shouldAsk(case.number("decisions")!!.toInt()))
    }

    /** Each step is [what, day, photos waiting after it, whether they are due]. */
    @Test fun countsOnlyAfterAYesAndSendsWeekly() = cases("steps").forEach { case ->
        var statistics = Statistics()
        var report: Report? = null
        case.list("steps").forEach { step ->
            val (what, day, waiting, due) = step as JsonArray
            val now = day.number.toLong() * DAY
            when (what.text) {
                "yes" -> statistics = statistics.choosing(true)
                "no" -> statistics = statistics.choosing(false)
                "count" -> statistics = statistics.counting(listOf(edit), now)
                "report" -> report = Report(app = "1.0", edits = statistics.edits)
                "sent" -> statistics = statistics.sent(report!!, now)
                else -> assertEquals("wait", what.text)
            }
            assertEquals("${case.text("name")} $step", waiting.number.toInt(), statistics.edits.sumOf { it.count })
            assertEquals("${case.text("name")} $step", due.text == "true", statistics.isDue(now))
        }
    }

    @Test fun storesTheStatistics() = cases("stored").forEach {
        assertEquals(it, json.encodeToJsonElement(json.decodeFromJsonElement<Statistics>(it)))
    }

    @Test fun sendsExactlyThis() {
        cases("reports").forEach { assertEquals(it, json.encodeToJsonElement(json.decodeFromJsonElement<Report>(it))) }
        val statistics = Statistics().choosing(true).counting(listOf(edit), now = 0)
        assertEquals(cases("reports")[0], json.encodeToJsonElement(Report(platform = "iphone", app = "1.0", edits = statistics.edits)))
    }

    /** The website is tested with these reports, and refuses a whole report with a style it doesn't know. */
    @Test fun reportsHoldEveryStyle() {
        val styles = cases("reports").flatMap { json.decodeFromJsonElement<Report>(it).edits }.map { it.style }
        assertEquals(StyleName.entries.map { it.key }.toSet(), styles.toSet())
    }
}
