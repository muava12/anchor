import 'package:anchor/app/app_bootstrap.dart';
import 'package:anchor/core/storage/preferences_repository.dart';
import 'package:anchor/core/theme/app_theme.dart';
import 'package:anchor/features/settings/domain/app_unlock_method.dart';
import 'package:anchor/features/settings/presentation/app_lock_controller.dart';
import 'package:anchor/features/settings/presentation/app_lock_gate.dart';
import 'package:anchor/features/settings/presentation/app_pin_controller.dart';
import 'package:anchor/features/settings/presentation/app_pin_screen.dart';
import 'package:anchor/features/settings/presentation/lock_back_observer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_pin_preferences.dart';

/// The gate over a two page app, with the lock on and the grace set.
class _Harness {
  _Harness(this.container, this.navigatorKey);

  final ProviderContainer container;
  final GlobalKey<NavigatorState> navigatorKey;

  bool get isCovered => container.read(appLockControllerProvider);
}

Future<_Harness> _pump(WidgetTester tester, {required int graceMinutes}) async {
  final container = ProviderContainer(
    overrides: [
      appBootstrapProvider.overrideWithValue(
        const AppBootstrap(
          appLockEnabled: true,
          lockGraceMinutes: 5,
          unlockMethod: AppUnlockMethod.pin,
        ),
      ),
      appLockGraceMinutesProvider.overrideWith(() => _Grace(graceMinutes)),
      preferencesRepositoryProvider.overrideWithValue(
        FakePinPreferences(record: recordFor('1234')),
      ),
      appPinHasherProvider.overrideWithValue(const FastPinHasher()),
    ],
  );
  addTearDown(container.dispose);
  // Registered before the app builds, as the app does with its own observer.
  final back = LockBackObserver(
    () => container.read(appLockControllerProvider),
  );
  tester.binding.addObserver(back);
  addTearDown(() => tester.binding.removeObserver(back));
  final navigatorKey = GlobalKey<NavigatorState>();
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        navigatorKey: navigatorKey,
        theme: AppTheme.light(),
        builder: (context, child) => AppLockGate(child: child!),
        home: const Scaffold(body: Text('the journal')),
        routes: {
          '/note': (context) => const Scaffold(body: Text('the harbour note')),
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  // The person is inside the app: the cover was answered.
  container.read(appLockControllerProvider.notifier).uncover();
  await tester.pumpAndSettle();
  return _Harness(container, navigatorKey);
}

class _Grace extends AppLockGraceMinutes {
  _Grace(this.minutes);

  final int minutes;

  @override
  int build() => minutes;
}

void main() {
  testWidgets('a switch of apps inside the grace window does not lock', (
    tester,
  ) async {
    final app = await _pump(tester, graceMinutes: 5);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();

    expect(app.isCovered, isFalse, reason: 'the window has not run out');
  });

  testWidgets('with no grace the cover is up as the app leaves', (
    tester,
  ) async {
    final app = await _pump(tester, graceMinutes: 0);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();

    expect(app.isCovered, isTrue);
  });

  testWidgets('back on the cover does not pop the note under it', (
    tester,
  ) async {
    final app = await _pump(tester, graceMinutes: 5);
    app.navigatorKey.currentState!.pushNamed('/note');
    await tester.pumpAndSettle();
    expect(find.text('the harbour note'), findsOneWidget);

    // The person cannot answer the cover yet, so it is up and locked.
    app.container.read(appLockControllerProvider.notifier).lock();
    await tester.pumpAndSettle();
    expect(find.byType(AppPinScreen), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    // The cover still hides the app, and the note under it is still there.
    expect(find.byType(AppPinScreen), findsOneWidget);
    app.container.read(appLockControllerProvider.notifier).uncover();
    await tester.pumpAndSettle();
    expect(
      find.text('the harbour note'),
      findsOneWidget,
      reason: 'the page under the cover was popped by the back gesture',
    );
  });
}
