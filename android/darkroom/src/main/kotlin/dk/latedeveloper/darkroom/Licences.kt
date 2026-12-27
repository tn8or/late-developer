package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.Language

/** What the app is made of, and the licence texts that have to follow it. Read from [LIST], which the build checks. */
object Licences {
    const val LIST = "list.txt"

    /** One text, and all that comes under it. */
    data class Licence(val name: String, val file: String, val parts: List<Part>)
    data class Part(val name: String, val use: String)

    fun read(list: String, language: Language): List<Licence> = list.lines().filter { it.isNotBlank() && !it.startsWith("#") }
        .map { line -> line.split("|").map { it.trim() } }
        .groupBy({ it[4] to it[5] }, { (_, name, english, danish) -> Part(name, if (language == Language.DANISH) danish else english) })
        .map { (licence, parts) -> Licence(licence.first, licence.second, parts) }
}
