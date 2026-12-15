import 'dart:async';

import 'package:anchor/app/app_bootstrap.dart';
import 'package:anchor/core/storage/preferences_repository.dart';
import 'package:anchor/core/theme/app_theme.dart';
import 'package:anchor/core/widgets/app_buttons.dart';
import 'package:anchor/features/settings/domain/app_unlock_method.dart';
import 'package:anchor/features/settings/presentation/app_lock_controller.dart';
import 'package:anchor/features/settings/presentation/app_lock_gate.dart';
import 'package:anchor/features/settings/presentation/app_pin_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_pin_preferences.dart';

class _FakeAuthenticator implements DeviceAuthenticator {
  _FakeAuthenticator({
    this.outcome = DeviceAuthOutcome.unlocked,
    this.holds = false,
  });

  /// What the device answers.
  final DeviceAuthOutcome outcome;

  /// While true the prompt stays up, so a test can look at the cover first.
  final bool holds;

  final _answers = <Completer<DeviceAuthOutcome>>[];

  int calls = 0;

  /// Lets the newest held prompt finish.
  void answer(DeviceAuthOutcome answer) {
    _answers.last.complete(answer);
  }

  @override
  Future<DeviceAuthOutcome> authenticate() {
    calls++;
    if (holds) {
      final answer = Completer<DeviceAuthOutcome>();
      _answers.add(answer);
      return answer.future;
    }
    return Future.value(outcome);
  }
}

/// Stands in for the probe, so a test decides whether the device can prompt.
class _StubBiometrics extends BiometricsAvailable {
  _StubBiometrics(this.available);

  final bool available;

  @override
  bool build() => available;
}

AppBootstrap _bootstrap({
  required bool isLocked,
  DateTime? lastUsedAt,
  int graceMinutes = 5,
  AppUnlockMethod unlockMethod = AppUnlockMethod.biometric,
  bool coverWasUp = false,
}) => AppBootstrap(
  appLockEnabled: isLocked,
  lockGraceMinutes: graceMinutes,
  unlockMethod: unlockMethod,
  coverWasUp: coverWasUp,
  lastUsedAt: lastUsedAt,
  userId: 'user-1',
);

ProviderContainer _container({
  required bool isLocked,
  required DeviceAuthenticator authenticator,
  DateTime? lastUsedAt,
  int graceMinutes = 5,
  AppUnlockMethod unlockMethod = AppUnlockMethod.biometric,
  bool biometrics = true,
  bool coverWasUp = false,
}) {
  final preferences = FakePinPreferences();
  final container = ProviderContainer(
    overrides: [
      appBootstrapProvider.overrideWithValue(
        _bootstrap(
          isLocked: isLocked,
          lastUsedAt: lastUsedAt,
          graceMinutes: graceMinutes,
          unlockMethod: unlockMethod,
          coverWasUp: coverWasUp,
        ),
      ),
      biometricsAvailableProvider.overrideWith(
        () => _StubBiometrics(biometrics),
      ),
      deviceAuthenticatorProvider.overrideWithValue(authenticator),
      preferencesRepositoryProvider.overrideWithValue(preferences),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

Future<_FakeAuthenticator> _pump(
  WidgetTester tester, {
  required bool isLocked,
  _FakeAuthenticator? authenticator,
  DateTime? lastUsedAt,
  int graceMinutes = 5,
  AppUnlockMethod unlockMethod = AppUnlockMethod.biometric,
  bool biometrics = true,
  bool coverWasUp = false,
}) async {
  final auth = authenticator ?? _FakeAuthenticator();
  final container = _container(
    isLocked: isLocked,
    authenticator: auth,
    lastUsedAt: lastUsedAt,
    graceMinutes: graceMinutes,
    unlockMethod: unlockMethod,
    biometrics: biometrics,
    coverWasUp: coverWasUp,
  );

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
  // A held prompt never settles, so pump once rather than waiting it out.
  if (auth.holds) {
    await tester.pump();
  } else {
    await tester.pumpAndSettle();
  }
  return auth;
}

void main() {
  testWidgets('shows the notes when the lock is off', (tester) async {
    final auth = await _pump(tester, isLocked: false);

    expect(find.text('a note about the harbour'), findsOneWidget);
    expect(find.byType(AppLockScreen), findsNothing);
    expect(auth.calls, 0);
  });

  testWidgets('covers the notes and asks the device on a locked start', (
    tester,
  ) async {
    final auth = await _pump(
      tester,
      isLocked: true,
      authenticator: _FakeAuthenticator(holds: true),
    );

    expect(find.byType(AppLockScreen), findsOneWidget);
    expect(find.text('Notesx is locked'), findsOneWidget);
    expect(auth.calls, 1);
  });

  testWidgets('uncovers the notes once the device lets the person in', (
    tester,
  ) async {
    final auth = await _pump(
      tester,
      isLocked: true,
      authenticator: _FakeAuthenticator(holds: true),
    );
    expect(find.byType(AppLockScreen), findsOneWidget);

    auth.answer(DeviceAuthOutcome.unlocked);
    await tester.pumpAndSettle();

    expect(find.byType(AppLockScreen), findsNothing);
    expect(find.text('a note about the harbour'), findsOneWidget);
  });

  testWidgets('keeps the cover and says so when the prompt fails', (
    tester,
  ) async {
    await _pump(
      tester,
      isLocked: true,
      authenticator: _FakeAuthenticator(outcome: DeviceAuthOutcome.failed),
    );

    expect(find.byType(AppLockScreen), findsOneWidget);
    expect(find.text('The device did not unlock. Try again.'), findsOneWidget);
  });

  testWidgets('a return while the pad is up never uncovers the notes', (
    tester,
  ) async {
    // The device prompt answers "Use PIN", so the pad is what guards the app.
    final auth = await _pump(
      tester,
      isLocked: true,
      authenticator: _FakeAuthenticator(outcome: DeviceAuthOutcome.dismissed),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AppPinScreen), findsOneWidget);

    // The person presses Back: the app goes to the launcher, then comes
    // straight back, well inside the five minute grace.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(
      find.byType(AppPinScreen),
      findsOneWidget,
      reason: 'the pad was never answered, so the cover must stay',
    );
    expect(auth.calls, 1);
  });

  test('the chosen way in is kept on the device', () async {
    final preferences = FakePinPreferences();
    final container = ProviderContainer(
      overrides: [
        appBootstrapProvider.overrideWithValue(_bootstrap(isLocked: true)),
        preferencesRepositoryProvider.overrideWithValue(preferences),
      ],
    );
    addTearDown(container.dispose);

    await container
        .read(appUnlockMethodSettingProvider.notifier)
        .set(AppUnlockMethod.pin);

    expect(container.read(appUnlockMethodSettingProvider), AppUnlockMethod.pin);
    expect(preferences.unlockMethod, AppUnlockMethod.pin);
  });

  testWidgets('a PIN-only lock never asks the device', (tester) async {
    final auth = await _pump(
      tester,
      isLocked: true,
      unlockMethod: AppUnlockMethod.pin,
    );

    expect(find.byType(AppPinScreen), findsOneWidget);
    expect(auth.calls, 0, reason: 'the device prompt must not open at all');
  });

  testWidgets('a device that cannot prompt falls back to the pad', (
    tester,
  ) async {
    final auth = await _pump(
      tester,
      isLocked: true,
      unlockMethod: AppUnlockMethod.biometric,
      biometrics: false,
    );

    expect(find.byType(AppPinScreen), findsOneWidget);
    expect(auth.calls, 0, reason: 'no sensor, so no prompt to open');
  });

  testWidgets('opens the PIN pad when the person cancels the prompt', (
    tester,
  ) async {
    await _pump(
      tester,
      isLocked: true,
      authenticator: _FakeAuthenticator(outcome: DeviceAuthOutcome.dismissed),
    );

    expect(find.byType(AppLockScreen), findsNothing);
    expect(find.byType(AppPinScreen), findsOneWidget);
    expect(find.text('Enter your PIN'), findsOneWidget);
  });

  testWidgets('opens the PIN pad when the device cannot prompt', (
    tester,
  ) async {
    await _pump(
      tester,
      isLocked: true,
      authenticator: _FakeAuthenticator(outcome: DeviceAuthOutcome.unavailable),
    );

    expect(find.byType(AppLockScreen), findsNothing);
    expect(find.byType(AppPinScreen), findsOneWidget);
    // The pad is the whole way in, so no message about the device is due.
    expect(find.text('Enter your PIN'), findsOneWidget);
  });

  testWidgets('the pad is the person\'s choice, so a return keeps it up', (
    tester,
  ) async {
    // The device prompt answers "Use PIN", which opens the pad.
    final auth = await _pump(
      tester,
      isLocked: true,
      authenticator: _FakeAuthenticator(outcome: DeviceAuthOutcome.dismissed),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AppPinScreen), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AppLockGate)),
    );

    // They leave for longer than the grace and come back.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    container
        .read(appLockControllerProvider.notifier)
        .debugMarkUsed(DateTime.now().subtract(const Duration(minutes: 10)));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(find.byType(AppPinScreen), findsOneWidget);
    expect(
      auth.calls,
      1,
      reason: 'the system prompt must not come back over the pad',
    );
  });

  testWidgets('covers the notes again when the app goes to the background', (
    tester,
  ) async {
    final auth = await _pump(
      tester,
      isLocked: true,
      authenticator: _FakeAuthenticator(holds: true),
    );
    auth.answer(DeviceAuthOutcome.unlocked);
    await tester.pumpAndSettle();
    expect(find.byType(AppLockScreen), findsNothing);

    // The default grace is five minutes, so push the last use out of it.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AppLockGate)),
    );

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    container
        .read(appLockControllerProvider.notifier)
        .debugMarkUsed(DateTime.now().subtract(const Duration(minutes: 10)));
    // A paused app draws no frame, so the cover shows on the way back.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    expect(find.byType(AppLockScreen), findsOneWidget);
    expect(auth.calls, 2);
  });

  testWidgets('a long stay outside the app asks, through the real return '
      'sequence', (tester) async {
    final auth = await _pump(
      tester,
      isLocked: true,
      authenticator: _FakeAuthenticator(holds: true),
    );
    auth.answer(DeviceAuthOutcome.unlocked);
    await tester.pumpAndSettle();
    expect(auth.calls, 1);

    // The person leaves and comes back ten minutes later, with the grace set
    // to one minute. Android reports the way back as paused -> hidden ->
    // inactive -> resumed, and Flutter synthesizes the hidden step itself.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AppLockGate)),
    );
    container.read(appLockGraceMinutesProvider.notifier).set(1);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    container
        .read(appLockControllerProvider.notifier)
        .debugMarkUsed(DateTime.now().subtract(const Duration(minutes: 10)));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(
      find.byType(AppLockScreen),
      findsOneWidget,
      reason: 'ten minutes away is outside a one minute grace',
    );
    expect(auth.calls, 2);
  });

  testWidgets('a return inside the grace of the last use does not ask', (
    tester,
  ) async {
    final auth = await _pump(tester, isLocked: true);
    await tester.pumpAndSettle();
    expect(auth.calls, 1);

    // The person keeps using the app well past the first unlock's window.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AppLockGate)),
    );
    container
        .read(appLockControllerProvider.notifier)
        .debugMarkUsed(DateTime.now().subtract(const Duration(minutes: 10)));

    // They leave now and come straight back.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    expect(
      auth.calls,
      1,
      reason: 'the grace must count from the last use, not the first unlock',
    );
  });

  testWidgets('a return inside the grace window does not ask again', (
    tester,
  ) async {
    final auth = await _pump(tester, isLocked: true);
    await tester.pumpAndSettle();
    expect(auth.calls, 1);

    // The person unlocked, then left and came back inside the window.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AppLockGate)),
    );
    container
        .read(appLockControllerProvider.notifier)
        .debugMarkUsed(DateTime.now());
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(find.byType(AppLockScreen), findsNothing);
    expect(auth.calls, 1, reason: 'the second entry must not prompt');
  });

  testWidgets('a cover built inside the grace window does not prompt', (
    tester,
  ) async {
    final auth = await _pump(tester, isLocked: true);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AppLockGate)),
    );
    container
        .read(appLockControllerProvider.notifier)
        .debugMarkUsed(DateTime.now());

    container.read(appLockControllerProvider.notifier).lock();
    await tester.pump();

    expect(find.byType(AppLockScreen), findsOneWidget);
    expect(auth.calls, 1, reason: 'the cover must not ask on its own');
  });

  testWidgets('a grace of zero always asks again', (tester) async {
    final auth = await _pump(tester, isLocked: true);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AppLockGate)),
    );
    container.read(appLockGraceMinutesProvider.notifier).set(0);
    container
        .read(appLockControllerProvider.notifier)
        .debugMarkUsed(DateTime.now());

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(auth.calls, 2, reason: 'a zero grace must not skip the prompt');
  });

  testWidgets('the cover offers an unlock button', (tester) async {
    await _pump(
      tester,
      isLocked: true,
      authenticator: _FakeAuthenticator(holds: true),
    );

    expect(find.text('Unlock'), findsOneWidget);
    expect(find.byType(Spinner), findsNothing);
  });

  testWidgets('a cold start inside the persisted grace does not prompt', (
    tester,
  ) async {
    final auth = await _pump(
      tester,
      isLocked: true,
      lastUsedAt: DateTime.now().subtract(const Duration(minutes: 1)),
    );

    expect(auth.calls, 0, reason: 'the persisted grace must skip the prompt');
    expect(find.text('a note about the harbour'), findsOneWidget);
    expect(find.byType(AppLockScreen), findsNothing);
  });

  testWidgets('a cold start never opens a cover that was already up', (
    tester,
  ) async {
    // The person left with the pad up, inside the grace, and the process died.
    final auth = await _pump(
      tester,
      isLocked: true,
      authenticator: _FakeAuthenticator(holds: true),
      lastUsedAt: DateTime.now().subtract(const Duration(minutes: 1)),
      coverWasUp: true,
    );
    await tester.pump();

    expect(find.byType(AppLockScreen), findsOneWidget);
    expect(
      auth.calls,
      1,
      reason: 'a cover that was never answered must ask again',
    );
  });

  testWidgets('a cold start outside the persisted grace prompts', (
    tester,
  ) async {
    final auth = await _pump(
      tester,
      isLocked: true,
      lastUsedAt: DateTime.now().subtract(const Duration(minutes: 10)),
    );

    expect(auth.calls, 1);
  });

  test(
    'turning the lock off stores the choice and takes the cover away',
    () async {
      final container = _container(
        isLocked: true,
        authenticator: _FakeAuthenticator(),
      );
      expect(container.read(appLockControllerProvider), isTrue);

      final problem = await container
          .read(appLockControllerProvider.notifier)
          .setEnabled(false);

      expect(problem, isNull);
      expect(container.read(appLockEnabledProvider), isFalse);
      expect(container.read(appLockControllerProvider), isFalse);
    },
  );

  test('a lock that is off does not cover the notes', () async {
    final container = _container(
      isLocked: false,
      authenticator: _FakeAuthenticator(),
    );

    container.read(appLockControllerProvider.notifier).lock();

    expect(container.read(appLockControllerProvider), isFalse);
  });
}
