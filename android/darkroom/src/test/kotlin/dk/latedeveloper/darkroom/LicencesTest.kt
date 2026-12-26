package dk.latedeveloper.darkroom

import java.io.File
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class LicencesTest {
    private val folder = File("../app/src/main/assets/licences")

    @Test fun `parts with the same text come together, in the order of the list`() {
        val list = Licences.read(
            """
            # a comment

            font a | Font A | the titles | Open Font | A.txt
            library x. | X | the screens | Apache | Apache.txt
            model m.tflite | M | the faces | Apache | Apache.txt
            """.trimIndent())
        assertEquals(listOf("Open Font" to "A.txt", "Apache" to "Apache.txt"), list.map { it.name to it.file })
        assertEquals(listOf(Licences.Part("X", "the screens"), Licences.Part("M", "the faces")), list[1].parts)
    }

    @Test fun `every text in the app is on the page, and every one on the page is in the app`() {
        val list = Licences.read(File(folder, Licences.LIST).readText())
        assertEquals(folder.list()!!.toSet() - Licences.LIST, list.map { it.file }.toSet())
        for (licence in list) {
            assertTrue(File(folder, licence.file).length() > 900, licence.file)
            assertTrue(licence.parts.all { it.name.isNotBlank() && it.use.isNotBlank() }, licence.name)
        }
    }
}
