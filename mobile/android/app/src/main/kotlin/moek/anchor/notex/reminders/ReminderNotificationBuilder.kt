package moek.anchor.notex.reminders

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
 * Builds and posts the reminder notification natively: ongoing, big text, and
 * native action buttons that reach [ReminderActionReceiver] even when the app
 * is closed (Done / Dismiss), with Snooze opening the standalone snooze
 * sheet ([SnoozeReminderActivity]) that re-arms the reminder without the
 * app. The full-screen and content intents point at
 * [FullScreenReminderActivity] so the reminder sheet shows on the lock
 * screen and home screen. The card stays in the shade while that sheet is
 * up, and [keepPosted] puts it back when the system dropped it.
 */
object ReminderNotificationBuilder {
    private const val CHANNEL_ID = "reminders"

    /**
     * Group key for one occurrence's card: its own key, so the shade keeps
     * every reminder as a separate card. A card posted with no group key
     * joins the system's automatic bundle for the app ("Notesx" with a
     * count), which hides the reminders behind one row.
     */
    fun groupKey(id: Int) = "anchor.notex.note:$id"

    fun show(
        context: Context,
        id: Int,
        noteId: String,
        title: String,
        body: String,
        snoozeNoteId: String,
        recurrence: String,
        atMillis: Long = 0L,
        tag: String = "",
        postedWhen: Long = 0L,
        quiet: Boolean = false,
    ): Long {
        ensureChannel(context)
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val flags = pendingFlags()
        // A re-post of a live occurrence keeps its original `when`, so the
        // card still reads as the same occurrence and the escalation guard
        // in [FsiEscalationReceiver] still matches it.
        val whenMs = if (postedWhen > 0L) postedWhen else System.currentTimeMillis()

        // A plain tap opens the note in the app; the notification id lets
        // MainActivity cancel this occurrence's escalation alarm.
        val tap = Intent(context, MainActivity::class.java).apply {
            putExtra("open_note_id", noteId)
            putExtra(ReminderActionReceiver.EXTRA_NOTIFICATION_ID, id)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
        val content = PendingIntent.getActivity(context, id, tap, flags)

        // Full-screen intent: the reminder sheet, so a heads-up lands on the
        // lock screen and home screen instead of just the shade.
        val sheet = FullScreenReminderActivity.buildIntent(
            context, noteId, title, body, id, recurrence, atMillis, tag, whenMs,
        )
        val fullScreen = PendingIntent.getActivity(context, id * 2 + 1, sheet, flags)

        val builder = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_check)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            // An alarm category lifts the card in the system's own ranking and
            // is what several OEM builds read before they let a full-screen
            // intent through. Priority high is the pre-Android-8 half of the
            // same promise, where the channel does not carry it.
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            // The note's own text may show on the lock screen; the sheet hides
            // the rest of the app, and the reminder is the point of the card.
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true)
            .setAutoCancel(false)
            .setShowWhen(true)
            .setWhen(whenMs)
            .setGroup(groupKey(id))
            .setContentIntent(content)
            .addAction(
                doneAction(context, id * 3 + 1, noteId, id)
            )
            .addAction(
                dismissAction(context, id * 3 + 2, noteId, id)
            )
            .addAction(
                snoozeAction(context, id * 3 + 3, noteId, title, body, recurrence, id, atMillis, tag)
            )
        // A quiet re-post only restores the card: no second heads-up, no
        // second full-screen launch, because the sheet is already up.
        if (quiet) {
            builder.setOnlyAlertOnce(true)
        } else {
            builder.setFullScreenIntent(fullScreen, true)
        }

        nm.notify(id, builder.build())
        // The `when` value: callers (Task 3 escalation) can tell when
        // this occurrence fired.
        return whenMs
    }

    /**
     * Puts this occurrence's card back into the shade when it is gone.
     *
     * The sheet's own full-screen launch makes some devices drop the card
     * from the shade, and the card must outlive the sheet: the user closes
     * the sheet and still finds the reminder in the notification list. The
     * card that is already there is left alone, so this never alerts twice.
     */
    fun keepPosted(
        context: Context,
        id: Int,
        noteId: String,
        title: String,
        body: String,
        recurrence: String,
        postedWhen: Long,
        atMillis: Long = 0L,
        tag: String = "",
    ) {
        if (id < 0 || isPosted(context, id, postedWhen)) return
        show(
            context, id, noteId, title, body, "", recurrence, atMillis, tag,
            postedWhen = postedWhen, quiet = true,
        )
    }

    /** True when this occurrence's card is in the shade right now. */
    private fun isPosted(context: Context, id: Int, postedWhen: Long): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        return nm.activeNotifications.any {
            it.id == id && (postedWhen <= 0L || it.notification.`when` == postedWhen)
        }
    }

    private fun doneAction(context: Context, code: Int, noteId: String, notificationId: Int): NotificationCompat.Action {
        val intent = Intent(context, ReminderActionReceiver::class.java).apply {
            action = ReminderActionReceiver.ACTION_DONE
            putExtra(ReminderActionReceiver.EXTRA_NOTE_ID, noteId)
            putExtra(ReminderActionReceiver.EXTRA_NOTIFICATION_ID, notificationId)
        }
        val pi = PendingIntent.getBroadcast(context, code, intent, pendingFlags())
        return NotificationCompat.Action.Builder(0, context.getString(R.string.reminder_action_done), pi).build()
    }

    private fun dismissAction(context: Context, code: Int, noteId: String, notificationId: Int): NotificationCompat.Action {
        val intent = Intent(context, ReminderActionReceiver::class.java).apply {
            action = ReminderActionReceiver.ACTION_DISMISS
            putExtra(ReminderActionReceiver.EXTRA_NOTE_ID, noteId)
            putExtra(ReminderActionReceiver.EXTRA_NOTIFICATION_ID, notificationId)
        }
        val pi = PendingIntent.getBroadcast(context, code, intent, pendingFlags())
        return NotificationCompat.Action.Builder(0, context.getString(R.string.reminder_action_dismiss), pi).build()
    }

    private fun snoozeAction(
        context: Context,
        code: Int,
        noteId: String,
        title: String,
        body: String,
        recurrence: String,
        notificationId: Int,
        atMillis: Long,
        tag: String,
    ): NotificationCompat.Action {
        // The standalone sheet re-arms the reminder natively; the extras it
        // needs (incl. notification_id) come straight off this occurrence.
        val intent = Intent(context, SnoozeReminderActivity::class.java).apply {
            putExtra(SnoozeReminderActivity.EXTRA_NOTE_ID, noteId)
            putExtra(SnoozeReminderActivity.EXTRA_TITLE, title)
            putExtra(SnoozeReminderActivity.EXTRA_BODY, body)
            putExtra(SnoozeReminderActivity.EXTRA_RECURRANCE, recurrence)
            putExtra(SnoozeReminderActivity.EXTRA_NOTIFICATION_ID, notificationId)
            putExtra(SnoozeReminderActivity.EXTRA_AT_MILLIS, atMillis)
            putExtra(SnoozeReminderActivity.EXTRA_TAG, tag)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        val pi = PendingIntent.getActivity(context, code, intent, pendingFlags())
        return NotificationCompat.Action.Builder(0, context.getString(R.string.reminder_action_snooze), pi).build()
    }

    private fun pendingFlags() =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        } else {
            PendingIntent.FLAG_UPDATE_CURRENT
        }

    private fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (nm.getNotificationChannel(CHANNEL_ID) != null) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            context.getString(R.string.reminder_channel_name),
            NotificationManager.IMPORTANCE_HIGH
        )
        channel.description = context.getString(R.string.reminder_channel_description)
        channel.enableVibration(true)
        nm.createNotificationChannel(channel)
    }
}