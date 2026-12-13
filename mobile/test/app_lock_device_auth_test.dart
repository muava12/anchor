import 'package:anchor/features/settings/presentation/app_lock_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';
import 'package:mocktail/mocktail.dart';

class _MockLocalAuth extends Mock implements LocalAuthentication {}

void main() {
  late _MockLocalAuth auth;

  setUpAll(() => registerFallbackValue(const <AndroidAuthMessages>[]));

  setUp(() => auth = _MockLocalAuth());

  /// Runs the adapter against a prompt that answers [succeeds].
  Future<DeviceAuthOutcome> ask({required bool succeeds}) {
    when(
      () => auth.authenticate(
        localizedReason: any(named: 'localizedReason'),
        authMessages: any(named: 'authMessages'),
        biometricOnly: any(named: 'biometricOnly'),
        persistAcrossBackgrounding: any(named: 'persistAcrossBackgrounding'),
      ),
    ).thenAnswer((_) async => succeeds);
    return LocalDeviceAuthenticator(auth).authenticate();
  }

  /// Runs the adapter against a prompt that fails with [error].
  Future<DeviceAuthOutcome> askFailing(Object error) {
    when(
      () => auth.authenticate(
        localizedReason: any(named: 'localizedReason'),
        authMessages: any(named: 'authMessages'),
        biometricOnly: any(named: 'biometricOnly'),
        persistAcrossBackgrounding: any(named: 'persistAcrossBackgrounding'),
      ),
    ).thenAnswer((_) => Future<bool>.error(error));
    return LocalDeviceAuthenticator(auth).authenticate();
  }

  /// What the adapter asked the plugin for.
  ({bool biometricOnly, Iterable<Object> messages}) asked() {
    final captured = verify(
      () => auth.authenticate(
        localizedReason: any(named: 'localizedReason'),
        authMessages: captureAny(named: 'authMessages'),
        biometricOnly: captureAny(named: 'biometricOnly'),
        persistAcrossBackgrounding: any(named: 'persistAcrossBackgrounding'),
      ),
    ).captured;
    return (
      messages: captured[0] as Iterable<Object>,
      biometricOnly: captured[1] as bool,
    );
  }

  test(
    'asks for biometrics only, so the sheet cannot offer the device PIN',
    () async {
      expect(await ask(succeeds: true), DeviceAuthOutcome.unlocked);

      expect(
        asked().biometricOnly,
        isTrue,
        reason: 'a device credential fallback shows the system PIN button',
      );
    },
  );

  test('labels the sheet button that leads to the app PIN', () async {
    await ask(succeeds: true);

    final android = asked().messages.whereType<AndroidAuthMessages>().single;
    expect(android.cancelButton, 'Use PIN');
  });

  test('the sheet button counts as a wish for the app PIN', () async {
    // Android reports the negative button and a dismissal the same way.
    final outcome = await askFailing(
      const LocalAuthException(code: LocalAuthExceptionCode.userCanceled),
    );

    expect(outcome, DeviceAuthOutcome.dismissed);
  });

  test('a device without biometrics is unavailable, not failed', () async {
    expect(
      await askFailing(
        const LocalAuthException(
          code: LocalAuthExceptionCode.noBiometricsEnrolled,
        ),
      ),
      DeviceAuthOutcome.unavailable,
    );
    expect(
      await askFailing(
        const LocalAuthException(code: LocalAuthExceptionCode.noCredentialsSet),
      ),
      DeviceAuthOutcome.unavailable,
    );
    expect(
      await askFailing(
        const LocalAuthException(
          code: LocalAuthExceptionCode.noBiometricHardware,
        ),
      ),
      DeviceAuthOutcome.unavailable,
    );
  });

  test(
    'a prompt the system stops is a failure, not a wish for the PIN',
    () async {
      expect(
        await askFailing(
          const LocalAuthException(code: LocalAuthExceptionCode.authInProgress),
        ),
        DeviceAuthOutcome.failed,
      );
    },
  );
}
