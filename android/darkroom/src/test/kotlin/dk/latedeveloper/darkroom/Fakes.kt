package dk.latedeveloper.darkroom

import dk.latedeveloper.rules.Box
import dk.latedeveloper.rules.Depth
import dk.latedeveloper.rules.Picture
import dk.latedeveloper.rules.Recipe
import java.io.IOException

internal const val NOW = 1_798_300_000L   // 26 December 2026

internal class FakeLibrary : Library {
    class Entry(var photo: LibraryPhoto, var sighting: Sighting?, val opens: Boolean = true, val video: List<VideoFrame> = emptyList())
    val entries = mutableMapOf<Long, Entry>()
    /** Private copies of what was shared to the app. */
    val handed = mutableMapOf<Long, Entry>()
    private var handedSoFar = 0L
    var access = true
    var looks = 0

    fun add(id: Long, taken: Long, place: Pair<Double, Double>? = null, screenshot: Boolean = false, shade: Int = 0, opens: Boolean = true, camera: String = "Pixel") {
        entries[id] = Entry(
            LibraryPhoto(id, modified = 1, size = 1, addedAt = taken, isScreenshot = screenshot),
            Sighting(taken, 0, camera, place?.first, place?.second, scene(id, shade)), opens,
        )
    }

    private fun entry(photo: LibraryPhoto) = entries[photo.mediaId] ?: handed.getValue(photo.mediaId)

    /** A shared copy of the photo [of]. Without [taken] it doesn't say when it was taken. */
    fun hand(of: Long, at: Long, taken: Long? = null, readable: Boolean = true, picture: Picture = scene(of)): LibraryPhoto {
        val photo = LibraryPhoto(-2 - handedSoFar++, modified = at, size = 2, addedAt = at, isScreenshot = false)
        handed[photo.mediaId] = Entry(photo, if (readable) Sighting(taken, 0, taken?.let { "Pixel" }, null, null, picture) else null)
        return photo
    }

    /** Set it before the photos are added. */
    var hasColour = false

    /** Every photo looks different, and is so dark that there is something to develop. */
    fun scene(id: Long, shade: Int = 0) = drawn(120, 90) { x, y ->
        val block = (x / 14 * 31 + y / 12 * 17 + id * 7919).hashCode() * 2654435 ushr 8 and 127
        val light = (block + 60 + shade).coerceIn(0, 255) / 2
        if (hasColour) (255 shl 24) or (light shl 16) or (light * 4 / 5 shl 8) or (light * 7 / 10) else grey(light)
    }

    override suspend fun photos() = if (access) entries.values.map { it.photo } else null
    override suspend fun photo(mediaId: Long) = if (access || mediaId < 0) (entries[mediaId] ?: handed[mediaId])?.photo else null
    override suspend fun handed() = handed.values.map { it.photo }
    override suspend fun letGo(mediaId: Long) { handed.remove(mediaId) }
    override suspend fun look(photo: LibraryPhoto): Sighting? { looks++; return entry(photo).sighting }
    override suspend fun picture(photo: LibraryPhoto, longest: Int): Picture? =
        entry(photo).takeIf { it.opens }?.sighting?.picture
    override suspend fun frames(photo: LibraryPhoto, longest: Int, see: (VideoFrame) -> Unit) = entry(photo).video.forEach(see)
    override suspend fun frame(photo: LibraryPhoto, seconds: Double) = entry(photo).video.find { it.seconds == seconds }?.picture
}

internal class FakeEyes : Eyes {
    /** Each belongs to a person of the same size. */
    var faces = emptyList<Box>()
    var things = emptyList<Thing>()
    var depth: Depth? = null
    val measured = mutableListOf<Picture>()
    override fun score(picture: Picture) = picture.argb.sumOf { (it and 255).toDouble() } / picture.argb.size
    override fun faces(picture: Picture) = faces
    /** Where the photo itself decides. */
    var thingsIn: (Picture) -> List<Thing> = { emptyList() }
    override fun things(picture: Picture) = things + thingsIn(picture) + faces.map { Thing(Thing.PERSON, it, 0.9) }
    override fun depth(picture: Picture): Depth? { measured += picture; return depth }
}

internal class FakeAlbum : Album {
    val saved = mutableListOf<Pair<Long, String>>()
    val depths = mutableListOf<Depth?>()
    var works = true
    override suspend fun save(photo: LibraryPhoto, recipe: Recipe, name: String, depth: Depth?) {
        if (!works) throw IOException("no room")
        saved += photo.mediaId to name
        depths += depth
        whileSaving()
    }

    /** What the user does while a copy is made. */
    var whileSaving: () -> Unit = {}
    var letsGo = true
    override suspend fun remove(name: String) {
        if (!letsGo) throw IOException("not ours")
        saved.removeAll { it.second == name }
    }
}

internal class FakePreviews : Previews {
    val kept = mutableMapOf<String, Picture>()
    override fun has(name: String) = name in kept
    override fun save(name: String, picture: Picture) { kept[name] = picture }
    override fun keepOnly(names: Set<String>) { kept.keys.retainAll(names) }
}
