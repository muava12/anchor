import 'package:anchor/app/app_bootstrap.dart';
import 'package:anchor/core/storage/preferences_repository.dart';
import 'package:anchor/core/theme/app_theme.dart';
import 'package:anchor/features/settings/domain/app_pin_attempts.dart';
import 'package:anchor/features/settings/presentation/app_lock_controller.dart';
import 'package:anchor/features/settings/presentation/app_lock_gate.dart';
import 'package:anchor/features/settings/presentation/app_pin_controller.dart';
import 'package:anchor/features/settings/presentation/app_pin_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'fake_pin_preferences.dart';

class _FakeAuthenticator implements DeviceAuthenticator {
  _FakeAuthenticator(this.outcome);

  final DeviceAuthOutcome outcome;

  @override
  Future<DeviceAuthOutcome> authenticate() async => outcome;
}

/// Pumps the gate on a locked start, so the device answer opens the PIN pad.
Future<ProviderContainer> _pumpCover(
  WidgetTester tester, {
  required FakePinPreferences preferences,
  DeviceAuthOutcome outcome = DeviceAuthOutcome.dismissed,
  bool settle = true,
}) async {
  final container = ProviderContainer(
    overrides: [
      appBootstrapProvider.overrideWithValue(
        const AppBootstrap(appLockEnabled: true, lockGraceMinutes: 5),
      ),
      preferencesRepositoryProvider.overrideWithValue(preferences),
      deviceAuthenticatorProvider.overrideWithValue(
        _FakeAuthenticator(outcome),
      ),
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
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump();
  }
  return container;
}

Future<void> _typePin(WidgetTester tester, String digits) async {
  for (final digit in digits.split('')) {
    await tester.tap(find.text(digit));
    await tester.pump();
  }
}

void main() {
  testWidgets('the right PIN uncovers the notes and marks the unlock', (
    tester,
  ) async {
    final preferences = FakePinPreferences(record: recordFor('1234'));
    final container = await _pumpCover(tester, preferences: preferences);
    expect(find.byType(AppPinScreen), findsOneWidget);

    await _typePin(tester, '1234');
    await tester.pumpAndSettle();

    expect(find.byType(AppPinScreen), findsNothing);
    expect(find.text('a note about the harbour'), findsOneWidget);
    expect(container.read(appLockControllerProvider), isFalse);
    verify(() => preferences.setLastUnlockedAt(any())).called(1);
  });

  testWidgets('a wrong PIN keeps the cover and counts the tries left', (
    tester,
  ) async {
    final preferences = FakePinPreferences(record: recordFor('1234'));
    final container = await _pumpCover(tester, preferences: preferences);

    await _typePin(tester, '9999');
    await tester.pumpAndSettle();

    expect(find.byType(AppPinScreen), findsOneWidget);
    expect(find.text('Wrong PIN. 4 tries left.'), findsOneWidget);
    expect(container.read(appLockControllerProvider), isTrue);
    expect(preferences.attempts.failed, 1);
  });

  testWidgets('the wait disables the keys', (tester) async {
    final preferences = FakePinPreferences(
      record: recordFor('1234'),
      attempts: AppPinAttempts(
        failed: 5,
        lockedUntil: DateTime.now().add(const Duration(seconds: 30)),
      ),
    );
    await _pumpCover(tester, preferences: preferences, settle: false);
    await tester.pump();

    expect(find.textContaining('Too many tries'), findsOneWidget);

    await _typePin(tester, '1234');
    await tester.pump();

    expect(find.byType(AppPinScreen), findsOneWidget);
    verifyNever(() => preferences.setAppPinAttempts(any()));
  });

  testWidgets('forgetting the PIN turns the lock off and shows the notes', (
    tester,
  ) async {
    final preferences = FakePinPreferences(record: recordFor('1234'));
    final container = await _pumpCover(tester, preferences: preferences);

    await tester.tap(find.text('Forgot PIN?'));
    await tester.pumpAndSettle();
    expect(find.text('Turn off the app lock?'), findsOneWidget);

    await tester.tap(find.text('Turn off'));
    await tester.pumpAndSettle();

    expect(find.byType(AppPinScreen), findsNothing);
    expect(find.text('a note about the harbour'), findsOneWidget);
    expect(container.read(appLockEnabledProvider), isFalse);
  });

  testWidgets('the cover leads to the PIN pad', (tester) async {
    final preferences = FakePinPreferences(record: recordFor('1234'));
    await _pumpCover(
      tester,
      preferences: preferences,
      outcome: DeviceAuthOutcome.failed,
    );
    expect(find.byType(AppLockScreen), findsOneWidget);

    await tester.tap(find.text('Use PIN'));
    await tester.pumpAndSettle();

    expect(find.byType(AppPinScreen), findsOneWidget);
    expect(find.text('Enter your PIN'), findsOneWidget);
  });

  testWidgets('the pad counts a try while no PIN is saved', (tester) async {
    final preferences = FakePinPreferences();
    final container = await _pumpCover(tester, preferences: preferences);

    await _typePin(tester, '1234');
    await tester.pumpAndSettle();

    expect(find.byType(AppPinScreen), findsOneWidget);
    expect(container.read(appLockControllerProvider), isTrue);
    expect(preferences.attempts.failed, 1);
  });
}
