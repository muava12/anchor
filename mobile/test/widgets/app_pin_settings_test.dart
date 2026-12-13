import 'package:anchor/app/app_bootstrap.dart';
import 'package:anchor/core/storage/preferences_repository.dart';
import 'package:anchor/core/theme/app_theme.dart';
import 'package:anchor/features/settings/presentation/app_lock_controller.dart';
import 'package:anchor/features/settings/presentation/app_pin_controller.dart';
import 'package:anchor/features/settings/presentation/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_pin_preferences.dart';

Future<ProviderContainer> _pumpSettings(
  WidgetTester tester, {
  required FakePinPreferences preferences,
  bool isLocked = false,
}) async {
  tester.view.physicalSize = const Size(1200, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      appBootstrapProvider.overrideWithValue(
        AppBootstrap(appLockEnabled: isLocked, lockGraceMinutes: 5),
      ),
      preferencesRepositoryProvider.overrideWithValue(preferences),
      appPinHasherProvider.overrideWithValue(const FastPinHasher()),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(theme: AppTheme.light(), home: const SettingsScreen()),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _typePin(WidgetTester tester, String digits) async {
  for (final digit in digits.split('')) {
    await tester.tap(find.text(digit));
    await tester.pump();
  }
}

void main() {
  testWidgets('turning the app lock on asks for a new PIN first', (
    tester,
  ) async {
    final preferences = FakePinPreferences();
    final container = await _pumpSettings(tester, preferences: preferences);

    await tester.tap(find.text('App lock'));
    await tester.pumpAndSettle();
    expect(find.text('Create a PIN'), findsOneWidget);

    await _typePin(tester, '1234');
    await tester.pumpAndSettle();
    expect(find.text('Repeat the PIN'), findsOneWidget);

    await _typePin(tester, '1234');
    await tester.pumpAndSettle();

    expect(find.text('Create a PIN'), findsNothing);
    expect(container.read(appLockEnabledProvider), isTrue);
    expect(preferences.record?.hash, '1234');
  });

  testWidgets('a repeated PIN that differs starts the sheet again', (
    tester,
  ) async {
    final preferences = FakePinPreferences();
    final container = await _pumpSettings(tester, preferences: preferences);

    await tester.tap(find.text('App lock'));
    await tester.pumpAndSettle();
    await _typePin(tester, '1234');
    await tester.pumpAndSettle();
    await _typePin(tester, '4321');
    await tester.pumpAndSettle();

    expect(find.text('The PINs do not match. Start again.'), findsOneWidget);
    expect(find.text('Create a PIN'), findsOneWidget);
    expect(container.read(appLockEnabledProvider), isFalse);
    expect(preferences.record, isNull);
  });

  testWidgets('turning the app lock off asks for the PIN', (tester) async {
    final preferences = FakePinPreferences(record: recordFor('1234'));
    final container = await _pumpSettings(
      tester,
      preferences: preferences,
      isLocked: true,
    );

    await tester.tap(find.text('App lock'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your current PIN'), findsOneWidget);

    await _typePin(tester, '9999');
    await tester.pumpAndSettle();
    expect(
      container.read(appLockEnabledProvider),
      isTrue,
      reason: 'a wrong PIN must not turn the lock off',
    );

    await _typePin(tester, '1234');
    await tester.pumpAndSettle();
    expect(container.read(appLockEnabledProvider), isFalse);
  });

  testWidgets(
    'the change PIN row stays dimmed and inert while the lock is off',
    (tester) async {
      await _pumpSettings(tester, preferences: FakePinPreferences());

      expect(find.text('Change PIN'), findsOneWidget);
      // The row does not answer taps, so the change-PIN sheet does not open.
      await tester.tap(find.text('Change PIN'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.text('Choose a new PIN'), findsNothing);
    },
  );

  testWidgets('the change PIN row is there while the lock is on', (
    tester,
  ) async {
    await _pumpSettings(
      tester,
      preferences: FakePinPreferences(record: recordFor('1234')),
      isLocked: true,
    );

    expect(find.text('Change PIN'), findsOneWidget);
  });

  testWidgets('changing the PIN asks for the current one, then the new twice', (
    tester,
  ) async {
    final preferences = FakePinPreferences(record: recordFor('1234'));
    await _pumpSettings(tester, preferences: preferences, isLocked: true);

    await tester.tap(find.text('Change PIN'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your current PIN'), findsOneWidget);

    await _typePin(tester, '1234');
    await tester.pumpAndSettle();
    expect(find.text('Choose a new PIN'), findsOneWidget);

    await _typePin(tester, '5678');
    await tester.pumpAndSettle();
    expect(find.text('Repeat the PIN'), findsOneWidget);

    await _typePin(tester, '5678');
    await tester.pumpAndSettle();

    expect(preferences.record?.hash, '5678');
  });
}
