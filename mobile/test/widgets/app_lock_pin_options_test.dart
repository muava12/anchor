import 'package:anchor/app/app_bootstrap.dart';
import 'package:anchor/core/storage/preferences_repository.dart';
import 'package:anchor/core/theme/app_theme.dart';
import 'package:anchor/features/settings/domain/app_unlock_method.dart';
import 'package:anchor/features/settings/presentation/app_lock_controller.dart';
import 'package:anchor/features/settings/presentation/app_lock_gate.dart';
import 'package:anchor/features/settings/presentation/app_pin_controller.dart';
import 'package:anchor/features/settings/presentation/app_pin_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'fake_pin_preferences.dart';

/// Asks the device once, then lets the person in: the first ask is the one the
/// cover itself makes, the second is the one the pad's control asks for.
class _ThenUnlocksAuthenticator implements DeviceAuthenticator {
  int calls = 0;

  @override
  Future<DeviceAuthOutcome> authenticate() async {
    calls++;
    return calls == 1
        ? DeviceAuthOutcome.dismissed
        : DeviceAuthOutcome.unlocked;
  }
}

class _StubBiometrics extends BiometricsAvailable {
  _StubBiometrics(this.available);

  final bool available;

  @override
  bool build() => available;
}

Future<void> _pumpGate(
  WidgetTester tester, {
  required AppUnlockMethod method,
  required bool biometrics,
  required _ThenUnlocksAuthenticator authenticator,
}) async {
  final preferences = FakePinPreferences(record: recordFor('1234'));
  final container = ProviderContainer(
    overrides: [
      appBootstrapProvider.overrideWithValue(
        AppBootstrap(
          appLockEnabled: true,
          lockGraceMinutes: 5,
          unlockMethod: method,
        ),
      ),
      biometricsAvailableProvider.overrideWith(
        () => _StubBiometrics(biometrics),
      ),
      deviceAuthenticatorProvider.overrideWithValue(authenticator),
      preferencesRepositoryProvider.overrideWithValue(preferences),
      appPinHasherProvider.overrideWithValue(const FastPinHasher()),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const AppLockGate(
          child: Scaffold(body: Text('a note about the harbour')),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The fingerprint key the pad puts in the corner beside the zero.
final fingerprintKey = find.byIcon(LucideIcons.fingerprint);

void main() {
  testWidgets('the pad on the cover offers the way back to the device', (
    tester,
  ) async {
    final authenticator = _ThenUnlocksAuthenticator();
    await _pumpGate(
      tester,
      method: AppUnlockMethod.biometric,
      biometrics: true,
      authenticator: authenticator,
    );

    expect(find.byType(AppPinScreen), findsOneWidget);
    expect(fingerprintKey, findsOneWidget);

    await tester.tap(fingerprintKey);
    await tester.pumpAndSettle();

    expect(authenticator.calls, 2);
    expect(find.byType(AppPinScreen), findsNothing);
    expect(find.text('a note about the harbour'), findsOneWidget);
  });

  testWidgets('with the PIN method the pad offers no way to the device', (
    tester,
  ) async {
    final authenticator = _ThenUnlocksAuthenticator();
    await _pumpGate(
      tester,
      method: AppUnlockMethod.pin,
      biometrics: true,
      authenticator: authenticator,
    );

    expect(find.byType(AppPinScreen), findsOneWidget);
    expect(fingerprintKey, findsNothing);
    expect(authenticator.calls, 0);
  });

  testWidgets('with no sensor the pad offers no way to the device', (
    tester,
  ) async {
    final authenticator = _ThenUnlocksAuthenticator();
    await _pumpGate(
      tester,
      method: AppUnlockMethod.biometric,
      biometrics: false,
      authenticator: authenticator,
    );

    expect(find.byType(AppPinScreen), findsOneWidget);
    expect(fingerprintKey, findsNothing);
    expect(authenticator.calls, 0);
  });
}
