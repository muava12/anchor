package moek.anchor.notex.recorder

import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import java.io.File

/**
 * Records a voice note in the foreground, so the microphone keeps running
 * when the app is in the background or gone.
 *
 * The recorder lives here, not in the Flutter plugin, because the plugin's
 * recorder dies with the activity. [Active] is held in the companion object,
 * which the app reads through [RecorderChannel]; the process holds both, so a
 * detached Flutter engine still finds the state when it comes back. When the
 * recording ends while the app is away, [Finished] waits for the app to pick
 * it up with `drainFinished`.
 */
class RecordingService : Service() {

    /** The recording that is running. */
    data class Active(
        val noteId: String,
        val title: String,
        val path: String,
        val startedAtMillis: Long,
        val pausedTotalMillis: Long,
        val pausedSinceMillis: Long?,
        val labels: Map<String, String>,
    ) {
        val paused: Boolean get() = pausedSinceMillis != null

        /** How much audio is in the file, at [now]: pauses do not count. */
        fun elapsedAt(now: Long): Long =
            now - startedAtMillis - pausedTotalMillis - (pausedSinceMillis?.let { now - it } ?: 0L)

        fun toMap(): Map<String, Any?> = mapOf(
            "noteId" to noteId,
            "title" to title,
            "path" to path,
            "startedAtMillis" to startedAtMillis,
            "pausedTotalMillis" to pausedTotalMillis,
            "pausedSinceMillis" to pausedSinceMillis,
            "paused" to paused,
            "elapsedMillis" to elapsedAt(System.currentTimeMillis()),
            "levels" to levelSnapshot(),
        )
    }

    /** A recording that ended while the app was away, kept for it to attach. */
    data class Finished(val noteId: String, val path: String, val durationMillis: Long) {
        fun toMap(): Map<String, Any?> = mapOf(
            "noteId" to noteId,
            "path" to path,
            "durationMillis" to durationMillis,
        )
    }

    companion object {
        const val NOTIFICATION_ID = 4310

        internal const val ACTION_START = "moek.anchor.notex.recorder.action.START"
        internal const val ACTION_PAUSE = "moek.anchor.notex.recorder.action.PAUSE"
        internal const val ACTION_RESUME = "moek.anchor.notex.recorder.action.RESUME"
        internal const val ACTION_STOP = "moek.anchor.notex.recorder.action.STOP"

        private const val EXTRA_NOTE_ID = "noteId"
        private const val EXTRA_TITLE = "title"
        private const val EXTRA_LABELS = "labels"

        /** Shorter than this and the file holds no audio worth keeping. */
        private const val MIN_DURATION_MILLIS = 500L

        /** How often the meter takes a reading, and how many it keeps. */
        private const val METER_INTERVAL_MILLIS = 90L
        private const val METER_LEVELS = 48

        /** MediaRecorder reports the peak as a 16-bit sample. */
        private const val MAX_AMPLITUDE = 32767.0

        private val meter = ArrayDeque<Double>()

        internal fun levelSnapshot(): List<Double> = synchronized(meter) { meter.toList() }

        private fun addLevel(level: Double) {
            synchronized(meter) {
                meter.addLast(level)
                while (meter.size > METER_LEVELS) meter.removeFirst()
            }
        }

        private fun clearLevels() {
            synchronized(meter) { meter.clear() }
        }

        @Volatile
        var active: Active? = null
            private set

        @Volatile
        private var finished: Finished? = null

        /** Hands the ended recording to the app, once. */
        fun drainFinished(): Finished? {
            val ended = finished
            finished = null
            return ended
        }

        fun start(context: Context, noteId: String, title: String, labels: Map<String, String>) {
            val intent = Intent(context, RecordingService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_NOTE_ID, noteId)
                putExtra(EXTRA_TITLE, title)
                putExtra(EXTRA_LABELS, HashMap(labels))
            }
            ContextCompat.startForegroundService(context, intent)
        }

        fun pause(context: Context) = signal(context, ACTION_PAUSE)

        fun resume(context: Context) = signal(context, ACTION_RESUME)

        fun stop(context: Context) = signal(context, ACTION_STOP)

        internal fun serviceIntent(context: Context, action: String): Intent =
            Intent(context, RecordingService::class.java).setAction(action)

        private fun signal(context: Context, action: String) {
            context.startService(serviceIntent(context, action))
        }
    }

    private var recorder: MediaRecorder? = null

    private val meterHandler = Handler(Looper.getMainLooper())

    /** Reads the input level so the bar in the app can draw its meter. */
    private val meterTick = object : Runnable {
        override fun run() {
            val record = recorder ?: return
            if (active?.paused != true) {
                val peak = try {
                    record.maxAmplitude
                } catch (error: IllegalStateException) {
                    0
                }
                addLevel((peak / MAX_AMPLITUDE).coerceIn(0.0, 1.0))
            }
            meterHandler.postDelayed(this, METER_INTERVAL_MILLIS)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_PAUSE -> pauseRecording()
            ACTION_RESUME -> resumeRecording()
            ACTION_STOP -> finishRecording()
            else -> begin(
                noteId = intent?.getStringExtra(EXTRA_NOTE_ID) ?: "",
                title = intent?.getStringExtra(EXTRA_TITLE) ?: "",
                labels = labelsOf(intent),
            )
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        // The system took the service: keep what was recorded rather than
        // throwing the audio away, and let the app attach it.
        meterHandler.removeCallbacks(meterTick)
        if (active != null) finishRecording()
        super.onDestroy()
    }

    private fun begin(noteId: String, title: String, labels: Map<String, String>) {
        if (active != null) {
            post()
            return
        }
        val started = Active(
            noteId = noteId,
            title = title,
            path = newFile().absolutePath,
            startedAtMillis = System.currentTimeMillis(),
            pausedTotalMillis = 0L,
            pausedSinceMillis = null,
            labels = labels,
        )
        // The shade must see the card within five seconds of the start call.
        active = started
        post()
        val record = newRecorder()
        try {
            record.setAudioSource(MediaRecorder.AudioSource.MIC)
            record.setOutputFormat(MediaRecorder.OutputFormat.MPEG_4)
            record.setAudioEncoder(MediaRecorder.AudioEncoder.AAC)
            record.setAudioChannels(1)
            record.setAudioSamplingRate(44100)
            record.setAudioEncodingBitRate(96000)
            record.setOutputFile(started.path)
            record.prepare()
            record.start()
            recorder = record
            clearLevels()
            meterHandler.postDelayed(meterTick, METER_INTERVAL_MILLIS)
        } catch (error: Exception) {
            record.release()
            File(started.path).delete()
            active = null
            endForeground()
        }
    }

    private fun pauseRecording() {
        val state = active ?: return
        if (state.paused) return
        try {
            recorder?.pause()
        } catch (error: IllegalStateException) {
            return
        }
        active = state.copy(pausedSinceMillis = System.currentTimeMillis())
        post()
    }

    private fun resumeRecording() {
        val state = active ?: return
        val pausedSince = state.pausedSinceMillis ?: return
        try {
            recorder?.resume()
        } catch (error: IllegalStateException) {
            return
        }
        active = state.copy(
            pausedTotalMillis = state.pausedTotalMillis + (System.currentTimeMillis() - pausedSince),
            pausedSinceMillis = null,
        )
        post()
    }

    private fun finishRecording() {
        val state = active ?: return
        meterHandler.removeCallbacks(meterTick)
        val record = recorder
        recorder = null
        active = null
        val duration = state.elapsedAt(System.currentTimeMillis())
        val file = File(state.path)
        var stopped = false
        if (record != null) {
            try {
                record.stop()
                stopped = true
            } catch (error: RuntimeException) {
                // Too short for the muxer to write a header: no audio there.
                stopped = false
            } finally {
                record.release()
            }
        }
        if (stopped && duration >= MIN_DURATION_MILLIS) {
            finished = Finished(state.noteId, state.path, duration)
        } else {
            file.delete()
        }
        endForeground()
    }

    /** Posts the card, or takes the service out of the foreground when idle. */
    private fun post() {
        val state = active
        if (state == null) {
            endForeground()
            return
        }
        val notification = RecorderNotifications.build(this, state)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun endForeground() {
        RecorderNotifications.cancel(this)
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun newFile(): File {
        val dir = File(filesDir, "recordings")
        dir.mkdirs()
        return File(dir, "recording_${System.currentTimeMillis()}.m4a")
    }

    @Suppress("DEPRECATION")
    private fun newRecorder(): MediaRecorder =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) MediaRecorder(this)
        else MediaRecorder()

    private fun labelsOf(intent: Intent?): Map<String, String> {
        val raw = intent?.getSerializableExtra(EXTRA_LABELS) as? HashMap<*, *> ?: return emptyMap()
        return raw.entries.associate { (key, value) ->
            key.toString() to value.toString()
        }
    }
}
