package dk.latedeveloper.rules

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import org.junit.Assert.assertEquals
import org.junit.Test

/** The Swift counterpart is SharperTests.swift. */
class SharperTest {
    @Test fun choosesASharperMoment() = Shared.cases("sharper.json", "choosing").forEach { case ->
        val chosen = Sharper.choose(frame(case.at("photo")!!), case.list("frames").map(::frame))
        assertEquals(case.text("name"), case.number("chosen")?.toInt(), chosen)
    }

    @Test fun opensTheVideoOnlyWhenItCanHelp() = Shared.cases("sharper.json", "seeking").forEach { case ->
        assertEquals("$case", case.flag("worth"), Sharper.isWorthSeeking(case.number("shaken")!!))
    }

    private fun frame(item: JsonElement): Sharper.Frame {
        val (fromPhoto, shaken, look, faces) = item as JsonArray
        return Sharper.Frame(fromPhoto.number, shaken.number, look.text.toULong(16), Sharper.Faces.of((faces as JsonArray).map { it.box }))
    }
}
