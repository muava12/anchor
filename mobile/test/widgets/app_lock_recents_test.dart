import 'package:anchor/app/app_bootstrap.dart';
import 'package:anchor/app/router/route_location.dart';
import 'package:anchor/core/storage/preferences_repository.dart';
import 'package:anchor/core/system/recents_screenshot.dart';
import 'package:anchor/core/theme/app_theme.dart';
import 'package:anchor/features/settings/domain/app_unlock_method.dart';
import 'package:anchor/features/settings/presentation/app_lock_gate.dart';
import 'package:anchor/features/settings/presentation/app_pin_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_pin_preferences.dart';

class _Recorder extends RecentsScreenshot {
  _Recorder(this.asked);

  final List<bool> asked;

  @override
  Future<void> set({required bool enabled}) async => asked.add(enabled);
}

class _FixedLocation extends RouteLocation {
  _FixedLocation(this.path);

  final String path;

  @override
  String build() => path;
}

/// Pumps the gate on [location] with the lock on, and records what it asks of
/// the system about the app switcher picture.
Future<List<bool>> _pumped(
  WidgetTester tester, {
  required String location,
}) async {
  final asked = <bool>[];
  final container = ProviderContainer(
    overrides: [
      appBootstrapProvider.overrideWithValue(
        const AppBootstrap(
          appLockEnabled: true,
          lockGraceMinutes: 5,
          unlockMethod: AppUnlockMethod.pin,
        ),
      ),
      preferencesRepositoryProvider.overrideWithValue(
        FakePinPreferences(record: recordFor('1234')),
      ),
      appPinHasherProvider.overrideWithValue(const FastPinHasher()),
      routeLocationProvider.overrideWith(() => _FixedLocation(location)),
      recentsScreenshotProvider.overrideWithValue(_Recorder(asked)),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const AppLockGate(
          child: Scaffold(body: Text('the harbour note')),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return asked;
}

void main() {
  test('an open note may show in the app switcher', () {
    expect(hidesAppInRecents('/note/abc'), isFalse);
    expect(hidesAppInRecents('/note/new'), isFalse);
    expect(hidesAppInRecents('/widget/note/abc'), isFalse);
  });

  test('the journal keeps its picture to itself', () {
    expect(hidesAppInRecents('/'), isTrue);
    expect(hidesAppInRecents('/journal'), isTrue);
    expect(hidesAppInRecents('/journal/edit/abc'), isTrue);
    expect(hidesAppInRecents('/trash'), isTrue);
    expect(hidesAppInRecents('/settings'), isTrue);
  });

  testWidgets('a note page lets the system keep its picture', (tester) async {
    expect(await _pumped(tester, location: '/note/abc'), [true]);
  });

  testWidgets('the journal turns the picture off', (tester) async {
    expect(await _pumped(tester, location: '/journal'), [false]);
  });

  testWidgets('a page that is still coming up keeps its picture', (
    tester,
  ) async {
    expect(await _pumped(tester, location: '/'), [false]);
  });
}
