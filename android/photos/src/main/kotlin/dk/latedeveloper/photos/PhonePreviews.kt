package dk.latedeveloper.photos

import android.graphics.Bitmap
import dk.latedeveloper.darkroom.Previews
import dk.latedeveloper.rules.Picture
import java.io.File

/** Screen-sized pictures of what is in the buffer, in the app's own storage. They can always be made again. */
class PhonePreviews(private val folder: File) : Previews {
    fun file(name: String) = File(folder, "$name.jpg")

    override fun has(name: String) = file(name).exists()

    override fun save(name: String, picture: Picture) {
        folder.mkdirs()
        val next = File(folder, "$name.next")
        val bitmap = picture.toBitmap()
        next.outputStream().use { bitmap.compress(Bitmap.CompressFormat.JPEG, 90, it) }
        bitmap.recycle()
        next.renameTo(file(name))
    }

    override fun keepOnly(names: Set<String>) {
        folder.listFiles().orEmpty().filter { it.extension != "jpg" || it.nameWithoutExtension !in names }.forEach { it.delete() }
    }
}
