import 'dart:async';

import 'package:flutter/material.dart';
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
import '../domain/app_unlock_method.dart';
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
        authMessages: [AndroidAuthMessages(cancelButton: l10n.appPinUsePin)],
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

/// How the app lock asks the person in. The person's choice, kept on device.
///
/// Turning the lock on always needs a PIN, so the PIN pad is a way in whatever
/// this says; this only decides whether the device's own prompt comes first.
class AppUnlockMethodSetting extends Notifier<AppUnlockMethod> {
  @override
  AppUnlockMethod build() => ref.watch(appBootstrapProvider).unlockMethod;

  Future<void> set(AppUnlockMethod method) async {
    state = method;
    await ref.read(preferencesRepositoryProvider).setUnlockMethod(method);
  }
}

final appUnlockMethodSettingProvider =
    NotifierProvider<AppUnlockMethodSetting, AppUnlockMethod>(
      AppUnlockMethodSetting.new,
    );

/// Whether this device can show its own prompt right now: the sensor, an
/// enrolled fingerprint, and no lockout.
///
/// It answers [true] until the probe returns, so the fingerprint choice is
/// never hidden from a person whose device has one. A false answer sends the
/// cover to the PIN pad instead of asking a device that cannot answer.
class BiometricsAvailable extends Notifier<bool> {
  var _disposed = false;

  @override
  bool build() {
    ref.onDispose(() => _disposed = true);
    unawaited(_probe());
    return true;
  }

  Future<void> _probe() async {
    bool available;
    try {
      available = await ref
          .read(localAuthenticationProvider)
          .canCheckBiometrics;
    } catch (error) {
      AppLogger.instance.warn(
        LogTags.auth,
        'Could not ask about the device prompt: $error',
      );
      available = false;
    }
    if (!_disposed) state = available;
  }
}

final biometricsAvailableProvider = NotifierProvider<BiometricsAvailable, bool>(
  BiometricsAvailable.new,
);

/// Whether the notes are covered right now.
///
/// Starts covered when the setting is on, so a cold start never shows a note
/// before the device authenticates the person.
@Riverpod(keepAlive: true)
class AppLockController extends _$AppLockController {
  /// True while the system prompt is up, so the pause it causes does not lock.
  bool _asking = false;

  /// The last time the person used the app: the moment the device let them in,
  /// or the moment the app left the screen. The grace window counts from here.
  DateTime? lastUsedAt;

  @override
  bool build() {
    lastUsedAt = ref.read(appBootstrapProvider).lastUsedAt;
    return ref.read(appLockEnabledProvider);
  }

  /// Covers the notes again. Does nothing while the lock is off.
  void lock() {
    if (!ref.read(appLockEnabledProvider) || _asking) return;
    // A field under the cover would keep the keyboard, and every keystroke
    // would land in a note nobody can see.
    FocusManager.instance.primaryFocus?.unfocus();
    state = true;
    unawaited(_rememberCover(true));
  }

  /// Clears the cover without asking the device. Used on a return inside the
  /// grace window.
  void uncover() {
    state = false;
    unawaited(_rememberCover(false));
  }

  /// Records whether the cover is up, so a cold start knows a way in was never
  /// answered and the grace window cannot open it.
  Future<void> _rememberCover(bool up) async {
    try {
      await ref.read(preferencesRepositoryProvider).setCoverWasUp(up);
    } catch (error) {
      AppLogger.instance.warn(
        LogTags.auth,
        'Could not save the cover state: $error',
      );
    }
  }

  /// True when the last use is inside the grace window, so a quick return does
  /// not ask the device again.
  bool isWithinGrace(DateTime now) {
    final at = lastUsedAt;
    final minutes = ref.read(appLockGraceMinutesProvider);
    if (at == null || minutes <= 0) return false;
    return now.difference(at) < Duration(minutes: minutes);
  }

  /// Records a use of the app without a prompt, so the grace window starts
  /// again. Called the moment the app leaves the screen.
  Future<void> markUsed(DateTime at) async {
    lastUsedAt = at;
    try {
      await ref.read(preferencesRepositoryProvider).setLastUsedAt(at);
    } catch (error) {
      AppLogger.instance.warn(
        LogTags.auth,
        'Could not save the last use time: $error',
      );
    }
  }

  @visibleForTesting
  void debugMarkUsed(DateTime at) {
    lastUsedAt = at;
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
  /// The grace window counts from this moment, whichever way they got in. A
  /// return inside the grace does not ask again, and leaving the screen counts
  /// as a use, so the window starts at the last use.
  Future<void> acceptUnlock() async {
    final now = DateTime.now();
    lastUsedAt = now;
    state = false;
    unawaited(_rememberCover(false));
    try {
      await ref.read(preferencesRepositoryProvider).setLastUsedAt(now);
    } catch (error) {
      AppLogger.instance.warn(
        LogTags.auth,
        'Could not save the last use time: $error',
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
