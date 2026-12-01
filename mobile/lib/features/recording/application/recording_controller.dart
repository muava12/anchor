import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:record/record.dart';

import '../../reminders/data/notification_gateway.dart';
import '../data/recorder_channel.dart';
import '../domain/recording.dart';

/// Why a recording did not start.
enum RecordingStartFailure { microphoneDenied, serviceUnavailable }

final recorderChannelProvider = Provider<RecorderChannel>(
  (ref) => const RecorderChannel(),
);

/// The recording the phone is running, or null. It outlives the screen: the
/// native service holds the microphone and this only mirrors its state.
final recordingControllerProvider =
    NotifierProvider<RecordingController, ActiveRecording?>(
      RecordingController.new,
    );

class RecordingController extends Notifier<ActiveRecording?> {
  /// How often the bar asks the service what it is doing, so the clock and the
  /// meter move while the recording runs.
  static const Duration pollInterval = Duration(milliseconds: 200);

  /// How long a start may take before the card is judged as not posted.
  static const Duration startTimeout = Duration(seconds: 3);

  /// How long a stop may take to hand its file over.
  static const Duration stopTimeout = Duration(seconds: 3);

  Timer? _ticker;

  @override
  ActiveRecording? build() {
    ref.onDispose(_stopTicker);
    return null;
  }

  RecorderChannel get _channel => ref.read(recorderChannelProvider);

  /// Picks up a recording that is already running, e.g. after the app was in
  /// the background.
  Future<ActiveRecording?> restore() async {
    final snapshot = await _read();
    state = snapshot;
    if (snapshot != null) _startTicker();
    return snapshot;
  }

  /// Opens the microphone in the foreground. Returns null on success, or the
  /// reason it did not start.
  Future<RecordingStartFailure?> start({
    required String noteId,
    required String title,
    required Map<String, String> labels,
  }) async {
    if (state != null) return null;
    final mic = AudioRecorder();
    try {
      if (!await mic.hasPermission()) {
        return RecordingStartFailure.microphoneDenied;
      }
    } finally {
      await mic.dispose();
    }
    await ref.read(notificationGatewayProvider).requestPermission();
    try {
      await _channel.start(noteId: noteId, title: title, labels: labels);
    } catch (_) {
      return RecordingStartFailure.serviceUnavailable;
    }
    final started = await _pollStart();
    if (started == null) return RecordingStartFailure.serviceUnavailable;
    state = started;
    _startTicker();
    return null;
  }

  Future<void> togglePause() async {
    final current = state;
    if (current == null) return;
    if (current.paused) {
      await _channel.resume();
    } else {
      await _channel.pause();
    }
    await _refresh();
  }

  /// Stops the recorder and returns what it recorded, for the caller to attach
  /// to the note.
  Future<FinishedRecording?> stop() async {
    final current = state;
    if (current == null) return null;
    await _channel.stop();
    final finished = await _pollFinished();
    _stopTicker();
    state = null;
    return finished;
  }

  /// A recording that ended while the app was away, waiting to be attached.
  Future<FinishedRecording?> takeFinished() async {
    try {
      return await _channel.drainFinished();
    } catch (_) {
      // No service on this phone (a test, or a platform without one).
      return null;
    }
  }

  Future<ActiveRecording?> _read() async {
    try {
      return await _channel.state();
    } catch (_) {
      return null;
    }
  }

  Future<void> _refresh() async {
    final snapshot = await _read();
    if (snapshot == null) _stopTicker();
    state = snapshot;
  }

  Future<ActiveRecording?> _pollStart() async {
    final deadline = DateTime.now().add(startTimeout);
    while (DateTime.now().isBefore(deadline)) {
      final snapshot = await _read();
      if (snapshot != null) return snapshot;
      await Future<void>.delayed(pollInterval);
    }
    return null;
  }

  Future<FinishedRecording?> _pollFinished() async {
    final deadline = DateTime.now().add(stopTimeout);
    while (DateTime.now().isBefore(deadline)) {
      try {
        final finished = await _channel.drainFinished();
        if (finished != null) return finished;
      } catch (_) {
        return null;
      }
      await Future<void>.delayed(pollInterval);
    }
    return null;
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(pollInterval, (_) => unawaited(_refresh()));
  }

  void _stopTicker() {
    _ticker?.cancel();
    _ticker = null;
  }
}
