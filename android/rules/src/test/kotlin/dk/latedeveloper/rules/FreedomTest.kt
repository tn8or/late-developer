package dk.latedeveloper.rules

import org.junit.Assert.assertEquals
import org.junit.Test

/** The Swift counterpart is FreedomTests.swift. */
class FreedomTest {
    @Test fun eachStepAllowsWhatItSays() {
        val steps = Shared.cases("freedom.json", "steps")
        assertEquals(steps.map { it.text("name") }, Freedom.entries.map { it.key })
        Freedom.entries.zip(steps).forEach { (freedom, step) ->
            assertEquals("$freedom", step.flag("ready"), freedom.isReady)
            assertEquals("$freedom", step.flag("mayRepair"), freedom.mayRepair)
        }
        assertEquals(Shared.read("freedom.json").flag("isChoice"), Freedom.isChoice)
    }

    @Test fun readsAStoredChoice() = Shared.cases("freedom.json", "chosen").forEach {
        assertEquals("$it", it.text("freedom"), Freedom.chosen(it.text("stored")).key)
    }

    @Test fun comesBackWhenTheChoiceChanges() = Shared.cases("freedom.json", "comesBack").forEach { case ->
        fun freedom(key: String) = Freedom.entries.first { it.key == case.text(key) }
        val item = Suggestion.new("id", Kind.SINGLE, listOf("p"), now = 0, device = "test")
            .developed("p", Recipe(balance = Balance.none, style = StyleName.MUTED.style), now = 0, freedom = freedom("from"))!!
            .copy(state = State.of(case.text("state")!!)!!, decidedAt = 0)
        assertEquals("$case", case.flag("again"), item.maySuggestAgain(now = 0, freedom = freedom("to"), isClearlyDifferent = case.flag("different")))
    }
}
