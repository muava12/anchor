import 'package:flutter/foundation.dart';

/// The recording the phone is running right now, as the native service
/// reports it. The service owns the microphone, so this is a snapshot: the bar
/// polls it while it is on screen.
@immutable
class ActiveRecording {
  const ActiveRecording({
    required this.noteId,
    required this.title,
    required this.path,
    required this.startedAt,
    this.pausedTotal = Duration.zero,
    this.pausedSince,
    this.levels = const [],
  });

  /// Reads the map the Android service sends, or null when it is not a
  /// recording.
  static ActiveRecording? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final noteId = raw['noteId'];
    final path = raw['path'];
    final startedAt = raw['startedAtMillis'];
    if (noteId is! String || path is! String || startedAt is! int) return null;
    return ActiveRecording(
      noteId: noteId,
      title: raw['title'] is String ? raw['title'] as String : '',
      path: path,
      startedAt: DateTime.fromMillisecondsSinceEpoch(startedAt),
      pausedTotal: Duration(
        milliseconds: raw['pausedTotalMillis'] is int
            ? raw['pausedTotalMillis'] as int
            : 0,
      ),
      pausedSince: switch (raw['pausedSinceMillis']) {
        final int millis => DateTime.fromMillisecondsSinceEpoch(millis),
        _ => null,
      },
      levels: switch (raw['levels']) {
        final List<Object?> list => [
          for (final level in list)
            if (level is num) level.toDouble().clamp(0.0, 1.0),
        ],
        _ => const [],
      },
    );
  }

  /// The note the recording belongs to.
  final String noteId;

  /// The note's title, shown on the card in the shade.
  final String title;

  /// Where the audio is written on this phone.
  final String path;

  final DateTime startedAt;

  /// How much of the recording was spent paused.
  final Duration pausedTotal;

  /// When the pause began, or null while it records.
  final DateTime? pausedSince;

  /// Recent input levels, oldest first, 0 (silence) to 1 (loud).
  final List<double> levels;

  bool get paused => pausedSince != null;

  /// How much audio is in the file at [now]: paused time does not count.
  Duration elapsedAt(DateTime now) {
    final paused = pausedSince;
    final running = paused == null ? Duration.zero : now.difference(paused);
    final elapsed = now.difference(startedAt) - pausedTotal - running;
    return elapsed.isNegative ? Duration.zero : elapsed;
  }

  /// True when the recording belongs to the note that is open.
  bool belongsTo(String? note) => note != null && noteId == note;
}

/// A recording that ended while the app was not on screen: the app attaches it
/// to its note the next time it looks.
@immutable
class FinishedRecording {
  const FinishedRecording({
    required this.noteId,
    required this.path,
    required this.duration,
  });

  static FinishedRecording? fromMap(Object? raw) {
    if (raw is! Map) return null;
    final noteId = raw['noteId'];
    final path = raw['path'];
    if (noteId is! String || path is! String) return null;
    return FinishedRecording(
      noteId: noteId,
      path: path,
      duration: Duration(
        milliseconds: raw['durationMillis'] is int
            ? raw['durationMillis'] as int
            : 0,
      ),
    );
  }

  final String noteId;
  final String path;
  final Duration duration;
}
