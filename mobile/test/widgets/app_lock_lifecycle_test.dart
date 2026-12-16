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

/// Sends the app away the way Android does, one legal step at a time.
void _leave(WidgetTester tester) {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
}

/// And back in, the reverse way.
void _return(WidgetTester tester) {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
}

/// Counts taps that reach the app while the cover is up.
int tapsWhileCovered = 0;

/// A field under the cover, which must not keep the keyboard.
final editorKey = GlobalKey();
late FocusNode editorFocus;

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
  editorFocus = FocusNode();
  addTearDown(editorFocus.dispose);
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
        home: Scaffold(
          body: Center(
            child: Column(
              children: [
                TextField(key: editorKey, focusNode: editorFocus),
                TextButton(
                  onPressed: () => tapsWhileCovered++,
                  child: const Text('the journal'),
                ),
              ],
            ),
          ),
        ),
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

    _leave(tester);
    await tester.pump();

    expect(app.isCovered, isFalse, reason: 'the window has not run out');
  });

  testWidgets('with no grace the cover is up as the app leaves', (
    tester,
  ) async {
    final app = await _pump(tester, graceMinutes: 0);

    _leave(tester);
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

  testWidgets('a return after the window locks again', (tester) async {
    final app = await _pump(tester, graceMinutes: 5);
    expect(app.isCovered, isFalse);

    _leave(tester);
    await tester.pump();
    // Ten minutes of real time pass while the app is away.
    app.container
        .read(appLockControllerProvider.notifier)
        .debugMarkUsed(DateTime.now().subtract(const Duration(minutes: 10)));

    _return(tester);
    await tester.pumpAndSettle();

    expect(app.isCovered, isTrue);
  });

  testWidgets('with the cover down the back arrow still leaves the page', (
    tester,
  ) async {
    final app = await _pump(tester, graceMinutes: 5);
    app.navigatorKey.currentState!.pushNamed('/note');
    await tester.pumpAndSettle();
    expect(find.text('the harbour note'), findsOneWidget);

    // No lock: the observer must let the arrow through.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('the harbour note'), findsNothing);
    expect(find.text('the journal'), findsOneWidget);
  });

  testWidgets('a tap never reaches the app while the cover is up', (
    tester,
  ) async {
    tapsWhileCovered = 0;
    final app = await _pump(tester, graceMinutes: 5);
    app.container.read(appLockControllerProvider.notifier).lock();
    await tester.pumpAndSettle();

    await tester.tap(find.text('the journal'), warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(tapsWhileCovered, 0);
  });

  testWidgets('a field under the cover does not keep the keyboard', (
    tester,
  ) async {
    final app = await _pump(tester, graceMinutes: 5);
    editorFocus.requestFocus();
    await tester.pumpAndSettle();
    expect(editorFocus.hasFocus, isTrue);

    app.container.read(appLockControllerProvider.notifier).lock();
    await tester.pumpAndSettle();

    expect(
      editorFocus.hasFocus,
      isFalse,
      reason: 'keystrokes would land in a note nobody can see',
    );
  });
}
