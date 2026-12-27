package dk.latedeveloper.app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.toArgb
import androidx.core.app.NotificationCompat
import dk.latedeveloper.darkroom.Words

/** The one kind of notification: something is ready. When to send it is decided in :rules. */
object Telling {
    private const val CHANNEL = "found"
    private const val ID = 1

    fun isAllowed(context: Context) = context.getSystemService(NotificationManager::class.java).areNotificationsEnabled()

    fun show(app: LateDeveloperApp, words: Words) {
        val manager = app.getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel(CHANNEL, app.getString(R.string.notification_channel), NotificationManager.IMPORTANCE_DEFAULT))
        val picture = app.darkroom.room.next()?.photos?.firstOrNull { it.recipe != null }
            ?.let { PhotoModel.load(app.darkroom.previews.file(it.photo), 1000) }?.asAndroidBitmap()
        val open = PendingIntent.getActivity(
            app, 0, Intent(app, MainActivity::class.java).putExtra(MainActivity.LOOK, true),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val notNow = PendingIntent.getBroadcast(app, 0, Intent(app, NotNow::class.java), PendingIntent.FLAG_IMMUTABLE)
        manager.notify(ID, NotificationCompat.Builder(app, CHANNEL)
            .setSmallIcon(R.drawable.ic_canister)
            .setColor(FilmBrown.toArgb())
            .setContentTitle(words.title)
            .setContentText(words.line)
            .setLargeIcon(picture)
            .setStyle(NotificationCompat.BigPictureStyle().bigPicture(picture).bigLargeIcon(null as Bitmap?))
            // A locked phone that hides private notifications only says that there is one.
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setContentIntent(open)
            .setAutoCancel(true)
            .addAction(0, app.getString(R.string.look), open)
            .addAction(0, app.getString(R.string.not_now), notNow)
            .build())
    }

    fun clear(context: Context) = context.getSystemService(NotificationManager::class.java).cancel(ID)
}

class NotNow : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = Telling.clear(context)
}
