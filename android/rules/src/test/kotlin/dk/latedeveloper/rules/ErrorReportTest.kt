package dk.latedeveloper.rules

import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.encodeToJsonElement
import org.junit.Assert.assertEquals
import org.junit.Test

/** The Swift counterpart is ErrorReportTests.swift. */
class ErrorReportTest {
    private val json = RecipeJson.json
    private fun cases(key: String) = Shared.cases("errors.json", key)
    private fun report(text: String, model: String = "samsung SM-S942B") = ErrorReport.of(text, model, system = "17", app = "0.1", build = "12")

    @Test fun sendsExactlyThis() {
        cases("reports").forEach { assertEquals(it, json.encodeToJsonElement(json.decodeFromJsonElement<ErrorReport>(it))) }
        assertEquals(cases("reports").single { it.text("platform") == "android" }, json.encodeToJsonElement(report("IOException at PhoneAlbum.kt:198")))
    }

    @Test fun sendsOneLineOfPlainLetters() = cases("text").forEach { case ->
        fun text(key: String) = case.text(key)!!.repeat(case.number("${if (key == "from") "" else key}${if (key == "from") "times" else "Times"}")?.toInt() ?: 1)
        assertEquals(case.text("name"), text("sent"), report(text("from")).text)
    }

    /** The website refuses a report with a longer or an empty one. */
    @Test fun theModelAlwaysFits() {
        assertEquals("m".repeat(60), report("x", model = "m".repeat(90)).model)
        assertEquals("unknown", report("x", model = "").model)
    }
}
