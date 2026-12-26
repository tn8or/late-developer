package dk.latedeveloper.photos

import android.graphics.Bitmap
import android.util.Base64
import android.util.Log
import java.io.ByteArrayOutputStream

const val TAG = "LateDeveloperTest"

/** A small copy in the log, for readers who can't reach the emulator. */
fun note(name: String, bitmap: Bitmap) {
    val small = Bitmap.createScaledBitmap(bitmap, 320, 320 * bitmap.height / bitmap.width, true)
    val text = Base64.encodeToString(ByteArrayOutputStream().also { small.compress(Bitmap.CompressFormat.JPEG, 60, it) }.toByteArray(), Base64.NO_WRAP)
    text.chunked(3000).forEach { Log.i(TAG, "PICTURE $name $it") }
}
