package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.Freedom
import java.io.File
import java.nio.file.Files
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals

class ChoiceTest {
    private val folder = Files.createTempDirectory("choice").toFile()

    @AfterTest fun clean() { folder.deleteRecursively() }

    @Test fun isClassicUntilSomethingElseIsChosenAndRemembersIt() {
        val file = File(folder, "darkroom/freedom")
        val choice = Choice(file)
        assertEquals(Freedom.CLASSIC, choice.current)
        choice.choose(Freedom.STEADY)
        assertEquals(Freedom.STEADY, choice.all.value)
        assertEquals(Freedom.STEADY, Choice(file).current)
        choice.choose(Freedom.CLASSIC)
        assertEquals(Freedom.CLASSIC, Choice(file).current)
    }

    @Test fun whatIsNotReadyCannotBeChosen() {
        val file = File(folder, "freedom")
        val choice = Choice(file)
        choice.choose(Freedom.WILD)
        assertEquals(Freedom.CLASSIC, choice.current)
        file.writeText("wild")
        assertEquals(Freedom.CLASSIC, Choice(file).current)
    }
}
