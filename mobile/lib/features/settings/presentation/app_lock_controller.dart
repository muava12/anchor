import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../app/app_bootstrap.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/logging/log_tags.dart';
import '../../../core/storage/preferences_repository.dart';
import '../../../l10n/l10n.dart';
import 'app_pin_controller.dart';

part 'app_lock_controller.g.dart';

/// Why the app lock could not be turned on, or could not let the person in.
enum AppLockProblem {
  /// The system stopped the prompt: a lockout, or another prompt already up.
  interrupted,

  /// The app lock cannot be on without an app PIN.
  pinMissing,
}

/// What the device's own prompt answered.
enum DeviceAuthOutcome {
  /// The person proved it is them.
  unlocked,

  /// The person closed the prompt, or pressed its one button, which says
  /// "Use PIN". That button means they want Anchor's own PIN pad instead.
  dismissed,

  /// The device has no screen lock, no enrolled biometrics, or no sensor.
  unavailable,

  /// The system stopped the prompt: a lockout, or another prompt already up.
  failed,
}

/// The device's own authentication, behind an interface so tests can stand in
/// for it.
abstract interface class DeviceAuthenticator {
  /// What the device answered.
  Future<DeviceAuthOutcome> authenticate();
}

@Riverpod(keepAlive: true)
DeviceAuthenticator deviceAuthenticator(Ref ref) =>
    LocalDeviceAuthenticator(ref.watch(localAuthenticationProvider));

@Riverpod(keepAlive: true)
LocalAuthentication localAuthentication(Ref ref) => LocalAuthentication();

class LocalDeviceAuthenticator implements DeviceAuthenticator {
  const LocalDeviceAuthenticator(this._auth);

  final LocalAuthentication _auth;

  @override
  Future<DeviceAuthOutcome> authenticate() async {
    final l10n = deviceL10n();
    try {
      final didAuthenticate = await _auth.authenticate(
        localizedReason: l10n.appLockReason,
        // Biometrics only, so the system sheet does not offer the device PIN.
        // Its single button is the way to Anchor's own PIN pad, and pressing
        // it answers `dismissed`, which opens that pad.
        biometricOnly: true,
        // The prompt survives the settings screen the person may have to open.
        persistAcrossBackgrounding: true,
        // Only Android is given a message: iOS keeps the plugin's defaults.
        authMessages: [
          AndroidAuthMessages(cancelButton: l10n.appPinUsePin),
        ],
      );
      return didAuthenticate
          ? DeviceAuthOutcome.unlocked
          : DeviceAuthOutcome.dismissed;
    } on LocalAuthException catch (error) {
      AppLogger.instance.warn(
        LogTags.auth,
        'App lock prompt failed: ${error.code.name}',
      );
      return switch (error.code) {
        LocalAuthExceptionCode.userCanceled => DeviceAuthOutcome.dismissed,
        LocalAuthExceptionCode.noCredentialsSet ||
        LocalAuthExceptionCode.noBiometricsEnrolled ||
        LocalAuthExceptionCode.noBiometricHardware =>
          DeviceAuthOutcome.unavailable,
        _ => DeviceAuthOutcome.failed,
      };
    } on PlatformException catch (error) {
      // Older Android versions answer this way on a device with no screen lock.
      AppLogger.instance.warn(
        LogTags.auth,
        'App lock prompt failed: ${error.code}',
      );
      return error.code == 'NotAvailable' || error.code == 'NotEnrolled'
          ? DeviceAuthOutcome.unavailable
          : DeviceAuthOutcome.failed;
    }
  }
}

/// Whether the app lock is on. The person's choice, kept on the device.
@Riverpod(keepAlive: true)
class AppLockEnabled extends _$AppLockEnabled {
  @override
  bool build() => ref.watch(appBootstrapProvider).appLockEnabled;

  Future<void> set(bool isEnabled) async {
    state = isEnabled;
    await ref.read(preferencesRepositoryProvider).setAppLockEnabled(isEnabled);
  }
}

/// How long a quick return skips the biometric prompt.
///
/// A `NotifierProvider` keeps the choice out of the code generation pipeline
/// that the rest of this file uses.
class AppLockGraceMinutes extends Notifier<int> {
  @override
  int build() => ref.watch(appBootstrapProvider).lockGraceMinutes;

  void set(int minutes) {
    state = minutes;
  }
}

final appLockGraceMinutesProvider = NotifierProvider<AppLockGraceMinutes, int>(
  AppLockGraceMinutes.new,
);

/// Whether the notes are covered right now.
///
/// Starts covered when the setting is on, so a cold start never shows a note
/// before the device authenticates the person.
@Riverpod(keepAlive: true)
class AppLockController extends _$AppLockController {
  /// True while the system prompt is up, so the pause it causes does not lock.
  bool _asking = false;

  /// The last time the device let the person in. A return inside the grace
  /// window does not ask again.
  DateTime? lastUnlockedAt;

  @override
  bool build() {
    lastUnlockedAt = ref.read(appBootstrapProvider).lastUnlockedAt;
    return ref.read(appLockEnabledProvider);
  }

  /// Covers the notes again. Does nothing while the lock is off.
  void lock() {
    if (!ref.read(appLockEnabledProvider) || _asking) return;
    state = true;
  }

  /// Clears the cover without asking the device. Used on a return inside the
  /// grace window.
  void uncover() {
    state = false;
  }

  /// True when the last unlock is inside the grace window, so a quick return
  /// does not ask the device again.
  bool isWithinGrace(DateTime now) {
    final at = lastUnlockedAt;
    final minutes = ref.read(appLockGraceMinutesProvider);
    if (at == null || minutes <= 0) return false;
    return now.difference(at) < Duration(minutes: minutes);
  }

  @visibleForTesting
  void debugMarkUnlocked(DateTime at) {
    lastUnlockedAt = at;
  }

  /// Asks the device to authenticate the person and uncovers the notes.
  ///
  /// The answer says what the cover does next: open the PIN pad, show the
  /// message, or nothing.
  Future<DeviceAuthOutcome> unlock() async {
    // A second ask while the prompt is up answers nothing useful, so it goes
    // to the PIN pad instead.
    if (_asking) return DeviceAuthOutcome.dismissed;
    _asking = true;
    try {
      final outcome = await ref
          .read(deviceAuthenticatorProvider)
          .authenticate();
      if (outcome == DeviceAuthOutcome.unlocked) await acceptUnlock();
      return outcome;
    } catch (error) {
      // The adapter maps the platform errors, so this is unexpected.
      AppLogger.instance.warn(LogTags.auth, 'App lock prompt failed: $error');
      return DeviceAuthOutcome.failed;
    } finally {
      _asking = false;
    }
  }

  /// Uncovers the notes because the person proved it is them: the device let
  /// them in, or they typed the app PIN.
  ///
  /// The grace window counts from this moment, whichever way they got in.
  Future<void> acceptUnlock() async {
    final now = DateTime.now();
    lastUnlockedAt = now;
    state = false;
    try {
      await ref.read(preferencesRepositoryProvider).setLastUnlockedAt(now);
    } catch (error) {
      AppLogger.instance.warn(
        LogTags.auth,
        'Could not save the last unlock time: $error',
      );
    }
  }

  /// Turns the lock on or off.
  ///
  /// The lock cannot be on without a PIN, so turning it on without one is
  /// refused. Turning it on does not ask the device: the caller checked the
  /// PIN just before, and a second prompt right after feels broken.
  Future<AppLockProblem?> setEnabled(bool isEnabled) async {
    if (isEnabled) {
      // One source of truth for the PIN, so the lock cannot turn on without
      // one the pad could check.
      final pins = await ref.read(appPinControllerProvider.future);
      if (!pins.hasPin) return AppLockProblem.pinMissing;
    }
    await ref.read(appLockEnabledProvider.notifier).set(isEnabled);
    state = false;
    return null;
  }
}
