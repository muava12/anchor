import 'dart:math' as math;

/// How many PIN tries failed, and the wait that follows too many.
///
/// The whole lockout rule lives here, so the cover and the PIN sheets cannot
/// disagree about it.
class AppPinAttempts {
  const AppPinAttempts({this.failed = 0, this.lockedUntil});

  /// Wrong PINs since the last success.
  final int failed;

  /// The moment the person may try again, or null when they may try now.
  final DateTime? lockedUntil;

  /// Tries allowed before the first wait.
  static const int freeTries = 5;

  static const Duration _firstWait = Duration(seconds: 30);
  static const Duration _longestWait = Duration(minutes: 5);

  /// True while the wait runs, so the keys must stay disabled.
  bool isLocked(DateTime now) {
    final until = lockedUntil;
    return until != null && now.isBefore(until);
  }

  /// How long is left of the wait at [now], or null when there is no wait.
  Duration? waitAt(DateTime now) {
    final until = lockedUntil;
    if (until == null) return null;
    final left = until.difference(now);
    return left > Duration.zero ? left : null;
  }

  /// How many tries are left before the first wait.
  int get triesLeft => math.max(0, freeTries - failed);

  /// The state after one more wrong PIN.
  ///
  /// The fifth failure waits 30 s; each further failure doubles the wait, up
  /// to five minutes.
  AppPinAttempts afterFailure(DateTime now) {
    final next = failed + 1;
    if (next < freeTries) return AppPinAttempts(failed: next);
    final doublings = (next - freeTries).clamp(0, 5);
    final seconds = _firstWait.inSeconds * (1 << doublings);
    final wait = math.min(seconds, _longestWait.inSeconds);
    return AppPinAttempts(
      failed: next,
      lockedUntil: now.add(Duration(seconds: wait)),
    );
  }

  /// The state after the right PIN.
  AppPinAttempts get cleared => const AppPinAttempts();

  Map<String, Object?> toJson() => {
    'failed': failed,
    if (lockedUntil case final until?)
      'lockedUntil': until.millisecondsSinceEpoch,
  };

  /// The attempts [json] holds; no attempts when it cannot be read.
  static AppPinAttempts fromJson(Object? json) {
    if (json is! Map) return const AppPinAttempts();
    final failed = json['failed'];
    final until = json['lockedUntil'];
    return AppPinAttempts(
      failed: failed is int && failed > 0 ? failed : 0,
      lockedUntil: until is int
          ? DateTime.fromMillisecondsSinceEpoch(until)
          : null,
    );
  }
}
