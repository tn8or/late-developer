package dk.latedeveloper.rules

import org.junit.Assert.assertEquals
import org.junit.Test

/** The Swift counterpart is ChangeTests.swift. */
class ChangeTest {
    @Test fun tellsWhetherACopyIsAnythingNew() = Shared.cases("change.json", "changes").forEach { case ->
        val name = case.text("name")!!
        val original = picture(300, 200, case.number("stripes")?.toInt())
        val recipe = Recipe(
            balance = case.obj("balance")?.let { RecipeJson.json.decodeFromJsonElement(Balance.serializer(), it) } ?: Balance.none,
            style = StyleName.of(case.text("style")!!)?.style ?: Style("neutral", listOf(0.0, 0.25, 0.5, 0.75, 1.0), 1.0, 0.0),
            crop = case.obj("crop")?.let { RecipeJson.json.decodeFromJsonElement(Crop.serializer(), it) },
            touch = case.obj("touch")?.let { RecipeJson.json.decodeFromJsonElement(Touch.serializer(), it) },
            moment = case.number("moment"),
        )
        case.number("amount")?.let { assertEquals(name, it, Change.amount(original, recipe), 0.02) }
        assertEquals(name, case.flag("enough"), Change.isEnough(original, recipe))
    }
}
