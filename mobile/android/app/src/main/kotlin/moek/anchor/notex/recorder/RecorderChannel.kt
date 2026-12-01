package moek.anchor.notex.recorder

import android.content.Context
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * MethodChannel between the app's recorder bar and [RecordingService].
 *
 * - `start` opens the microphone in the foreground; the app then polls
 *   `state` until the card is up, and shows an error if it never is.
 * - `pause` / `resume` / `stop` ask the service, which owns the recorder.
 * - `state` reports the running recording, or null.
 * - `drainFinished` hands over a recording that ended while the app was away,
 *   so the app can attach it to its note.
 * - `sdkInt` lets the app skip the foreground services this device is too old
 *   for instead of failing silently.
 */
class RecorderChannel(
    private val context: Context,
    channel: MethodChannel,
) : MethodChannel.MethodCallHandler {

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> {
                val noteId = call.argument<String>("noteId") ?: ""
                val title = call.argument<String>("title") ?: ""
                val labels = LinkedHashMap<String, String>()
                call.argument<Map<String, String>>("labels")?.forEach { (key, value) ->
                    labels[key] = value
                }
                RecordingService.start(context, noteId, title, labels)
                result.success(true)
            }

            "pause" -> {
                RecordingService.pause(context)
                result.success(true)
            }

            "resume" -> {
                RecordingService.resume(context)
                result.success(true)
            }

            "stop" -> {
                RecordingService.stop(context)
                result.success(true)
            }

            "state" -> result.success(RecordingService.active?.toMap())

            "drainFinished" -> result.success(RecordingService.drainFinished()?.toMap())

            else -> result.notImplemented()
        }
    }
}
