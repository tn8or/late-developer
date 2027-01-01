package dk.latedeveloper.rules

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import org.junit.Assert.assertEquals
import org.junit.Test

/** people.json. The Swift counterpart is AcquaintancesTests.swift. */
class AcquaintancesTest {
    @Test fun looksAlike() = Shared.cases("people.json", "alike").forEach { case ->
        fun look(numbers: JsonElement) = numbers.numbers.map { it.toFloat() }.toFloatArray()
        val answer = Likeness.find(
            look(case.at("look")!!), kind(case.text("kind")!!),
            case.obj("groups")!!.mapValues { group -> (group.value as JsonArray).map(::look) },
            case.obj("owners").orEmpty().mapValues { it.value.text },
        )
        val expected = when (val group = case.text("is")!!) {
            "new" -> Likeness.New
            "unsure" -> Likeness.Unsure
            else -> Likeness.Group(group)
        }
        assertEquals(case.text("name"), expected, answer)
    }

    /** In the data someone's id is the name they got first, and g1-2 is the second one seen in group g1. */
    @Test fun knowsPeopleAndAnimals() = Shared.cases("people.json", "knowing").forEach { case ->
        var all = Acquaintances().let { if (case.flag("off")) it else it.turnOn() }
        case.obj("seen")!!.forEach { (group, seen) ->
            val texts = (seen as JsonArray).map { it.text }
            texts.drop(1).forEachIndexed { i, photo -> all = all.add(Sighting("$group-${i + 1}", photo, kind(texts[0]), group)) }
        }
        case.list("steps").forEach { step ->
            val parts = step as JsonArray
            val what = parts.getOrNull(1)?.text.orEmpty()
            val only = (parts.last() as? JsonArray)?.map { it.text }?.toSet()
            all = when (val action = parts[0].text) {
                "on" -> all.turnOn()
                "off" -> all.turnOff()
                "name" -> all.name(what, parts[2].text, parts[2].text, only)
                "join" -> all.join(what, parts[2].text, only)
                "leave" -> all.leave(what, only)
                "wrong" -> all.notThem(what, parts[2].text)
                "right" -> all.isThem(what, parts[2].text)
                "notNow" -> all.notNow(what, today = 100)
                "never" -> all.neverAsk(what)
                "regroup" -> all.regroup((parts[2] as JsonObject).mapValues { it.value.text }, kind(what))
                "forget" -> all.forget(what)
                "forgetForGood" -> all.forget(what, never = true)
                "remove" -> all.remove(what)
                "hide" -> all.hide(what, true)
                "show" -> all.hide(what, false)
                "rename" -> all.rename(what, parts[2].text)
                else -> error("unknown step $action")
            }
        }
        all = Json.decodeFromString(Acquaintances.serializer(), Json.encodeToString(Acquaintances.serializer(), all))
        val name = case.text("name")
        if ("ask" in case) assertEquals(name, case.text("ask"), all.toAskAbout(100).firstOrNull())
        if ("askByItself" in case) assertEquals(name, case.text("askByItself"), all.toAskAbout(100, byItself = true).firstOrNull())
        if ("askAll" in case) assertEquals(name, case.list("askAll").map { it.text }, all.toAskAbout(100))
        case.obj("askLater")?.let { later -> later.keys.forEach { assertEquals(name, later.text(it), all.toAskAbout(100 + it.toLong(), byItself = true).firstOrNull()) } }
        case.list("before").map { it as JsonObject }.forEach { before ->
            val finds = before.list("finds").map { find -> (find as JsonArray).map { it.text }.toSet() }
            val today = before.number("day")?.toLong() ?: 100
            assertEquals(name, before.list("ask").map { it.text }, all.toAskBefore(finds, today))
            assertEquals(name, before.list("wait").map { it.text }, finds.map { all.mustWait(it, today).toString() })
        }
        case.obj("who")?.let { who -> who.keys.forEach { assertEquals("$name: $it", who.text(it), all.who(it)?.name) } }
        case.obj("choices")?.let { choices -> choices.keys.forEach { group -> assertEquals(name, choices.list(group).map { it.text }, all.choices(group).map { it.name }) } }
        case.obj("likely")?.let { likely -> likely.keys.forEach { group -> assertEquals(name, likely.list(group).map { it.text }, all.likely(group).map { it.name }) } }
        case.obj("named")?.let { named ->
            val corrected = case.obj("corrected")?.mapValues { it.value.text }.orEmpty()
            named.keys.forEach { photo -> assertEquals(name, named.list(photo).map { it.text }, all.named(photo, corrected).map { (if (it.isCorrected) "not " else "") + it.someone.name }) }
        }
        case.obj("strangers")?.let { strangers ->
            val corrected = case.obj("corrected")?.mapValues { it.value.text }.orEmpty()
            strangers.keys.forEach { photo ->
                assertEquals(name, strangers.list(photo).map { one -> (one as JsonArray).map { it.text } }, all.strangers(photo, corrected).map { one -> listOf(one.sighting) + one.likely.map { it.name } })
            }
        }
        case.obj("unnamed")?.let { unnamed -> unnamed.keys.forEach { group -> assertEquals(name, unnamed.list(group).map { it.text }, all.unnamed(group).map { it.id }) } }
        case.obj("with")?.let { with -> assertEquals(name, with.list("names").map { it.text }, all.company(with.list("photos").map { it.text }).map { it.name }) }
        if ("hidden" in case) assertEquals(name, case.list("hidden").map { it.text }.toSet(), all.hiddenPhotos)
    }

    private fun kind(key: String) = Sighting.Kind.entries.first { it.key == key }
}
