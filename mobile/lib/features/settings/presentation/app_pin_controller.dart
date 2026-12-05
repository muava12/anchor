import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../../../core/logging/log_tags.dart';
import '../../../core/storage/preferences_repository.dart';
import '../domain/app_pin.dart';
import '../domain/app_pin_attempts.dart';

/// The app PIN and the tries that failed against it.
@immutable
class AppPinState {
  const AppPinState({this.record, this.attempts = const AppPinAttempts()});

  /// Null until the person makes a PIN.
  final AppPinRecord? record;

  final AppPinAttempts attempts;

  bool get hasPin => record != null;
}

/// The one place that reads, checks and writes the app PIN.
///
/// `AsyncNotifier` keeps it out of the code generation pipeline the rest of
/// the settings providers use.
/// The hasher the app uses. Tests stand in a fast one, so a widget test does
/// not pay for the 100 000 rounds PBKDF2 needs.
final appPinHasherProvider = Provider<AppPinHasher>(
  (ref) => const AppPinHasher(),
);

class AppPinController extends AsyncNotifier<AppPinState> {
  AppPinHasher get _hasher => ref.read(appPinHasherProvider);

  @override
  Future<AppPinState> build() => _load();

  Future<AppPinState> _load() async {
    try {
      final preferences = ref.read(preferencesRepositoryProvider);
      return AppPinState(
        record: await preferences.getAppPinRecord(),
        attempts: await preferences.getAppPinAttempts(),
      );
    } catch (error) {
      AppLogger.instance.warn(
        LogTags.settings,
        'Reading the app PIN failed',
        error: error,
      );
      return const AppPinState();
    }
  }

  /// True once a PIN is saved. Awaits the first read when still loading.
  Future<bool> hasPin() async => (await future).hasPin;

  /// Saves [pin], replacing any earlier one, and hands back the free tries.
  Future<void> setPin(AppPin pin) async {
    final record = await _hasher.hash(pin);
    try {
      await ref.read(preferencesRepositoryProvider).setAppPinRecord(record);
    } catch (error) {
      AppLogger.instance.warn(
        LogTags.settings,
        'Saving the app PIN failed',
        error: error,
      );
      return;
    }
    await _saveAttempts(const AppPinAttempts());
    state = AsyncData(AppPinState(record: record));
  }

  /// Forgets the PIN, so the app lock cannot stay on.
  Future<void> clearPin() async {
    try {
      await ref.read(preferencesRepositoryProvider).setAppPinRecord(null);
    } catch (error) {
      AppLogger.instance.warn(
        LogTags.settings,
        'Forgetting the app PIN failed',
        error: error,
      );
    }
    await _saveAttempts(const AppPinAttempts());
    state = const AsyncData(AppPinState());
  }

  /// True when [pin] is the saved one.
  ///
  /// A wrong PIN counts, and too many bring a wait. While the wait runs no PIN
  /// is checked at all.
  Future<bool> verify(AppPin pin) async {
    final current = state.value ?? await future;
    final now = DateTime.now();
    if (current.attempts.isLocked(now)) return false;
    final record = current.record;
    // A lock left on with no PIN cannot be opened, but the tries still count,
    // so the pad does not offer unlimited guesses.
    if (record == null) {
      final attempts = current.attempts.afterFailure(now);
      await _saveAttempts(attempts);
      state = AsyncData(AppPinState(attempts: attempts));
      return false;
    }
    if (await _hasher.verify(pin, record)) {
      await _saveAttempts(const AppPinAttempts());
      state = AsyncData(AppPinState(record: record));
      return true;
    }
    final attempts = current.attempts.afterFailure(now);
    await _saveAttempts(attempts);
    state = AsyncData(AppPinState(record: record, attempts: attempts));
    return false;
  }

  /// The tries must survive a restart, so they outlive a force close.
  Future<void> _saveAttempts(AppPinAttempts attempts) async {
    try {
      await ref.read(preferencesRepositoryProvider).setAppPinAttempts(attempts);
    } catch (error) {
      AppLogger.instance.warn(
        LogTags.settings,
        'Saving the app PIN tries failed',
        error: error,
      );
    }
  }
}

final appPinControllerProvider =
    AsyncNotifierProvider<AppPinController, AppPinState>(
      AppPinController.new,
    );
