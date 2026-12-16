import 'dart:async';

import 'package:anchor/app/app_bootstrap.dart';
import 'package:anchor/core/storage/preferences_repository.dart';
import 'package:anchor/core/theme/app_theme.dart';
import 'package:anchor/features/settings/domain/app_pin.dart';
import 'package:anchor/features/settings/presentation/app_pin_controller.dart';
import 'package:anchor/features/settings/presentation/app_pin_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'fake_pin_preferences.dart';

/// A hasher whose check stays in flight until the test lets it through, so a
/// test can look at the pad while the verify runs.
class _HeldPinHasher extends AppPinHasher {
  _HeldPinHasher();

  final Completer<void> gate = Completer<void>();

  @override
  Future<bool> verify(AppPin pin, AppPinRecord record) async {
    await gate.future;
    return pin.value == record.hash;
  }
}

Future<ProviderContainer> _pumpPad(
  WidgetTester tester, {
  required AppPinHasher hasher,
  VoidCallback? onUseDevice,
}) async {
  final preferences = FakePinPreferences(record: recordFor('1234'));
  final container = ProviderContainer(
    overrides: [
      appBootstrapProvider.overrideWithValue(
        const AppBootstrap(appLockEnabled: true, lockGraceMinutes: 5),
      ),
      preferencesRepositoryProvider.overrideWithValue(preferences),
      appPinHasherProvider.overrideWithValue(hasher),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Center(
            child: AppPinPad(
              subtitle: 'Unlock with your 4-digit Anchor PIN.',
              onAccepted: () async {},
              onUseDevice: onUseDevice,
            ),
          ),
        ),
      ),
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

/// The dots' sideways shift in pixels, or 0 when the pad does not move them.
double _dotsShift(WidgetTester tester) {
  final finds = find.descendant(
    of: find.byType(PinDots),
    matching: find.byType(Transform),
  );
  if (finds.evaluate().isEmpty) return 0;
  final transform = tester.widget<Transform>(finds.first);
  return transform.transform.getTranslation().x;
}

/// The fingerprint key the pad puts in the corner beside the zero.
final fingerprintKey = find.byIcon(LucideIcons.fingerprint);

void main() {
  testWidgets('the pad says it is checking the moment the last digit lands', (
    tester,
  ) async {
    final hasher = _HeldPinHasher();
    await _pumpPad(tester, hasher: hasher);

    await _typePin(tester, '1234');
    await tester.pump();

    expect(find.text('Checking…'), findsOneWidget);
    expect(find.text('Unlock with your 4-digit Anchor PIN.'), findsNothing);

    hasher.gate.complete();
    await tester.pumpAndSettle();

    expect(find.text('Checking…'), findsNothing);
  });

  testWidgets('a wrong PIN shakes the dots and lets them settle', (
    tester,
  ) async {
    await _pumpPad(tester, hasher: const FastPinHasher());

    await _typePin(tester, '9999');
    await tester.pump();
    await tester.pump();

    expect(_dotsShift(tester), 0);
    await tester.pump(const Duration(milliseconds: 90));
    final moved = _dotsShift(tester);
    expect(moved, isNot(0));

    await tester.pumpAndSettle();
    expect(_dotsShift(tester), 0);
    expect(find.text('Wrong PIN. 4 tries left.'), findsOneWidget);
  });

  testWidgets('with reduced motion the dots do not shake', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

    await _pumpPad(tester, hasher: const FastPinHasher());

    await _typePin(tester, '9999');
    await tester.pump();
    await tester.pump();

    for (var index = 0; index < 5; index++) {
      await tester.pump(const Duration(milliseconds: 60));
      expect(_dotsShift(tester), 0);
    }
    expect(find.text('Wrong PIN. 4 tries left.'), findsOneWidget);
  });

  testWidgets('a pad with no way back to the device shows no control for it', (
    tester,
  ) async {
    await _pumpPad(tester, hasher: const FastPinHasher());

    expect(fingerprintKey, findsNothing);
  });

  testWidgets('with a way back the pad shows the control and taps it', (
    tester,
  ) async {
    var calls = 0;
    await _pumpPad(
      tester,
      hasher: const FastPinHasher(),
      onUseDevice: () => calls++,
    );

    expect(fingerprintKey, findsOneWidget);

    await tester.tap(fingerprintKey);
    await tester.pumpAndSettle();

    expect(calls, 1);
  });

  testWidgets('the way back sits in the keypad corner, beside the zero', (
    tester,
  ) async {
    await _pumpPad(tester, hasher: const FastPinHasher(), onUseDevice: () {});

    final key = tester.getCenter(fingerprintKey);
    final zero = tester.getCenter(find.text('0'));
    expect(key.dy, moreOrLessEquals(zero.dy, epsilon: 1));
    expect(key.dx, lessThan(zero.dx));
  });
}
