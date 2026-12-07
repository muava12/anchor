package moek.anchor.notex.recorder

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat
import moek.anchor.notex.MainActivity
import moek.anchor.notex.R

/**
 * The ongoing card in the shade while a voice note records: the note's title,
 * a clock, and two buttons that reach [RecordingService] without the app.
 *
 * The labels come from the app's own strings, so the shade reads in the same
 * words as the bar in the app.
 */
object RecorderNotifications {

    private const val CHANNEL_ID = "recording"

    fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Recording",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            description = "Shows while a voice note is being recorded."
            setShowBadge(false)
            setSound(null, null)
            enableVibration(false)
        }
        manager.createNotificationChannel(channel)
    }

    fun build(context: Context, state: RecordingService.Active): Notification {
        ensureChannel(context)
        val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        val labels = state.labels
        val recording = labels["recording"] ?: "Recording"
        val paused = labels["paused"] ?: "Paused"
        val pause = labels["pause"] ?: "Pause"
        val resume = labels["resume"] ?: "Resume"
        val stop = labels["stop"] ?: "Stop"

        val open = PendingIntent.getActivity(
            context,
            0,
            Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            flags,
        )
        val toggle = PendingIntent.getService(
            context,
            1,
            RecordingService.serviceIntent(
                context,
                if (state.paused) RecordingService.ACTION_RESUME
                else RecordingService.ACTION_PAUSE,
            ),
            flags,
        )
        val stopIntent = PendingIntent.getService(
            context,
            2,
            RecordingService.serviceIntent(context, RecordingService.ACTION_STOP),
            flags,
        )

        val elapsed = elapsedLabel(state.elapsedAt(System.currentTimeMillis()))
        val builder = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_record)
            .setContentTitle(state.title.ifBlank { recording })
            .setContentIntent(open)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(true)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            // Its own group: the recorder card must not join the reminder cards
            // in one bundled row.
            .setGroup("anchor.notex.recorder")
            .addAction(
                if (state.paused) R.drawable.ic_rec_play else R.drawable.ic_rec_pause,
                if (state.paused) resume else pause,
                toggle,
            )
            .addAction(R.drawable.ic_rec_stop, stop, stopIntent)

        if (state.paused) {
            // A chronometer cannot stop, so a paused card shows a still clock.
            builder
                .setUsesChronometer(false)
                .setWhen(System.currentTimeMillis())
                .setContentText("$paused · $elapsed")
        } else {
            // Counting from the unmoving start keeps the clock right after a
            // pause: Android ticks it from `when`.
            builder
                .setUsesChronometer(true)
                .setWhen(state.startedAtMillis + state.pausedTotalMillis)
                .setContentText(recording)
        }
        return builder.build()
    }

    fun cancel(context: Context) {
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.cancel(RecordingService.NOTIFICATION_ID)
    }

    /** Minutes and seconds, both two digits, as the bar in the app shows them. */
    private fun elapsedLabel(millis: Long): String {
        val total = (millis / 1000).coerceAtLeast(0)
        val minutes = (total / 60).toString().padStart(2, '0')
        val seconds = (total % 60).toString().padStart(2, '0')
        return "$minutes:$seconds"
    }
}
