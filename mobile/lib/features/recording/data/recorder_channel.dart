import 'package:flutter/services.dart';

import '../domain/recording.dart';

/// The app's side of the Android recorder service.
///
/// The service owns the microphone; this only asks it to start, pause, resume
/// and stop, and reads back what it is doing.
class RecorderChannel {
  const RecorderChannel([this._channel = const MethodChannel(channelName)]);

  static const String channelName = 'moek.anchor.notex/recorder';

  final MethodChannel _channel;

  /// Opens the microphone in the foreground service, so the recording survives
  /// the app leaving the screen.
  Future<void> start({
    required String noteId,
    required String title,
    required Map<String, String> labels,
  }) async {
    await _channel.invokeMethod<bool>('start', {
      'noteId': noteId,
      'title': title,
      'labels': labels,
    });
  }

  /// The recording that is running, or null when nothing records.
  Future<ActiveRecording?> state() async =>
      ActiveRecording.fromMap(await _channel.invokeMethod<Object?>('state'));

  Future<void> pause() async {
    await _channel.invokeMethod<bool>('pause');
  }

  Future<void> resume() async {
    await _channel.invokeMethod<bool>('resume');
  }

  Future<void> stop() async {
    await _channel.invokeMethod<bool>('stop');
  }

  /// A recording that ended while the app was away, handed over once.
  Future<FinishedRecording?> drainFinished() async => FinishedRecording.fromMap(
    await _channel.invokeMethod<Object?>('drainFinished'),
  );
}
