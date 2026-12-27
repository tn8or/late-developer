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
            assertEquals("$freedom", step.flag("mayRepairFaces"), freedom.mayRepairFaces)
        }
        assertEquals(Shared.read("freedom.json").flag("isChoice"), Freedom.isChoice)
    }

    @Test fun readsAStoredChoice() = Shared.cases("freedom.json", "chosen").forEach {
        assertEquals("$it", it.text("freedom"), Freedom.chosen(it.text("stored")).key)
    }
}
