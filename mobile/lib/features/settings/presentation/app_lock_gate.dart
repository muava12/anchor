import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/app_bootstrap.dart';
import '../../../app/router/route_location.dart';
import '../../../core/system/recents_screenshot.dart';
import '../../../core/theme/context_extensions.dart';
import '../../../core/theme/tokens/anchor_tokens.dart';
import '../../../core/widgets/anchor_dialog.dart';
import '../../../core/widgets/anchor_logo.dart';
import '../../../core/widgets/app_buttons.dart';
import '../../../l10n/l10n.dart';
import '../domain/app_unlock_method.dart';
import 'app_lock_controller.dart';
import 'app_pin_controller.dart';
import 'app_pin_screen.dart';

/// Which way the cover asks the person in.
enum _LockStep {
  /// The device's own prompt, with a button that leads to the PIN pad.
  device,

  /// Anchor's own PIN pad.
  pin,
}

/// Covers the app while the lock is on and the device has not authenticated the
/// person.
///
/// The covered app stays mounted underneath, so a note that was open is still
/// there after unlocking, and the cover is drawn over the screen the person
/// left.
class AppLockGate extends ConsumerStatefulWidget {
  const AppLockGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends ConsumerState<AppLockGate>
    with WidgetsBindingObserver {
  /// The cover's only state: one value says which way it asks, so the device
  /// prompt and the PIN pad can never both be up. It starts on the way the
  /// person chose, so the first frame already shows the pad they asked for.
  _LockStep _step = _LockStep.device;

  /// The message under the cover or the pad, set by the last device answer.
  AppLockProblem? _problem;

  /// Whether the cover was up as the app left the screen. The grace window
  /// skips the device prompt for a session the person had already opened; it
  /// must never open a cover that was still up, or pressing Back on the pad
  /// would show the notes on the next return.
  bool _coveredOnLeave = false;

  /// The way the cover asks: the device first only when the person chose it
  /// and the device can actually answer.
  _LockStep _initialStep() {
    if (ref.read(appUnlockMethodSettingProvider) == AppUnlockMethod.pin) {
      return _LockStep.pin;
    }
    return ref.read(biometricsAvailableProvider)
        ? _LockStep.device
        : _LockStep.pin;
  }

  @override
  void initState() {
    super.initState();
    _step = _initialStep();
    // A cold start reads the last leave: if the cover was up, the grace window
    // must not open it.
    _coveredOnLeave = ref.read(appBootstrapProvider).coverWasUp;
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _handleForeground();
      _publishRecentsPrivacy(ref.read(routeLocationProvider));
    });
  }

  /// Tells the system whether it may keep a picture of this page. The journal
  /// hides, an open note shows itself: the person asked for the note they are
  /// reading to still be there in the app switcher.
  void _publishRecentsPrivacy(String path) {
    unawaited(
      ref
          .read(recentsScreenshotProvider)
          .set(enabled: !hidesAppInRecents(path)),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Cover the notes the moment the app leaves the screen, so the switch to
    // another app does not show them, and the thumbnail the system keeps shows
    // the cover instead of the note. The gate asks on the way back, after the
    // grace check.
    //
    // Only `paused` means the app left the screen. Flutter synthesizes
    // `hidden` on both ways of the trip (out: paused, in: inactive), so a
    // `hidden` handler that counted a use restarted the grace window on the
    // way back in: a return after any length of time then looked like a return
    // inside the grace, and the cover came off without an ask.
    switch (state) {
      case AppLifecycleState.paused:
        // Leaving the screen is also a use of the app, so the grace window
        // starts here. Read the cover before raising it: this keeps the answer
        // for the way back in.
        final controller = ref.read(appLockControllerProvider.notifier);
        _coveredOnLeave = ref.read(appLockControllerProvider);
        unawaited(controller.markUsed(DateTime.now()));
        // A window that is still open covers nothing: raising the cover on
        // every switch of apps made a quick trip look like an instant lock.
        // The cover comes up on the way back, once the window has run out.
        if (ref.read(appLockGraceMinutesProvider) <= 0) controller.lock();
      case AppLifecycleState.hidden:
        // Covers the notes on the way out only when nothing is waiting for the
        // way back in, and touches nothing else.
        if (ref.read(appLockGraceMinutesProvider) <= 0) {
          ref.read(appLockControllerProvider.notifier).lock();
        }
      case AppLifecycleState.resumed:
        _handleForeground();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  void _handleForeground() {
    if (!ref.read(appLockEnabledProvider)) return;
    final controller = ref.read(appLockControllerProvider.notifier);
    final covered = _coveredOnLeave;
    _coveredOnLeave = false;
    // The grace only skips the prompt for a session that was open when the
    // app left. If the cover was up, the way in was never answered.
    if (!covered && controller.isWithinGrace(DateTime.now())) {
      controller.uncover();
      return;
    }
    // Out of the window, so the cover comes up now, before the notes show.
    if (!ref.read(appLockControllerProvider)) controller.lock();
    // The person chose the pad, so it stays up: asking the device on every
    // return put the system prompt back over their choice, and they had to
    // dismiss it again each time.
    if (_step == _LockStep.pin) return;
    // PIN only, or a device that cannot prompt: the pad is the whole way in.
    if (ref.read(appUnlockMethodSettingProvider) == AppUnlockMethod.pin ||
        !ref.read(biometricsAvailableProvider)) {
      setState(() => _step = _LockStep.pin);
      return;
    }
    _askDevice();
  }

  /// Asks the device, then moves the cover: away when the person got in, to
  /// the PIN pad when they want the PIN instead, or to the message.
  Future<void> _askDevice() async {
    final outcome = await ref.read(appLockControllerProvider.notifier).unlock();
    if (!mounted) return;
    setState(() {
      switch (outcome) {
        case DeviceAuthOutcome.unlocked:
          _step = _LockStep.device;
          _problem = null;
        case DeviceAuthOutcome.dismissed:
          _step = _LockStep.pin;
          _problem = null;
        case DeviceAuthOutcome.unavailable:
          // No fingerprint to ask for, so the pad is the only way in.
          _step = _LockStep.pin;
          _problem = null;
        case DeviceAuthOutcome.failed:
          _step = _LockStep.device;
          _problem = AppLockProblem.interrupted;
      }
    });
  }

  void _usePin() {
    setState(() {
      _step = _LockStep.pin;
      _problem = null;
    });
  }

  /// The person chose the PIN by mistake, so the pad hands them back to the
  /// device's own prompt: the same ask the cover makes on its own.
  void _useDevice() {
    setState(() {
      _step = _LockStep.device;
      _problem = null;
    });
    unawaited(_askDevice());
  }

  /// The PIN pad accepted the PIN, so the notes show, exactly as after the
  /// device let the person in.
  Future<void> _acceptPin() async {
    await ref.read(appLockControllerProvider.notifier).acceptUnlock();
    if (!mounted) return;
    setState(() {
      _step = _LockStep.device;
      _problem = null;
    });
  }

  /// The person forgot the PIN, so the lock turns off and the notes show.
  ///
  /// The PIN is forgotten too: the dialog says so, and turning the lock back on
  /// asks for a new one. Notes are not encrypted and the lock only hides them,
  /// so a forgotten PIN must not be a dead end.
  Future<void> _turnOffLock() async {
    final confirmed = await showAnchorDialog(
      context,
      title: context.l10n.appPinForgotTitle,
      message: context.l10n.appPinForgotBody,
      confirmLabel: context.l10n.appPinForgotConfirm,
    );
    if (!confirmed || !mounted) return;
    await ref.read(appPinControllerProvider.notifier).clearPin();
    await ref.read(appLockControllerProvider.notifier).setEnabled(false);
    if (!mounted) return;
    setState(() {
      _step = _LockStep.device;
      _problem = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(routeLocationProvider, (_, next) {
      _publishRecentsPrivacy(next);
    });
    final isLocked =
        ref.watch(appLockEnabledProvider) &&
        ref.watch(appLockControllerProvider);
    // The pad is only an alternative when the device prompt is the way in the
    // person chose, and the device can answer at all.
    final canUseDevice =
        ref.watch(appUnlockMethodSettingProvider) ==
            AppUnlockMethod.biometric &&
        ref.watch(biometricsAvailableProvider);
    return Stack(
      children: [
        ExcludeSemantics(
          excluding: isLocked,
          child: TickerMode(enabled: !isLocked, child: widget.child),
        ),
        if (isLocked)
          Positioned.fill(
            child: switch (_step) {
              _LockStep.device => AppLockScreen(
                problem: _problem,
                onUsePin: _usePin,
                onUnlock: _askDevice,
              ),
              _LockStep.pin => AppPinScreen(
                onUnlocked: _acceptPin,
                onForgotPin: _turnOffLock,
                onUseDevice: canUseDevice ? _useDevice : null,
              ),
            },
          ),
      ],
    );
  }
}

/// The cover itself. The gate decides when to ask the device.
class AppLockScreen extends StatefulWidget {
  const AppLockScreen({
    super.key,
    required this.onUnlock,
    required this.onUsePin,
    this.problem,
  });

  final AppLockProblem? problem;

  /// Asks the device again.
  final Future<void> Function() onUnlock;

  /// Leaves the device prompt alone and opens the PIN pad.
  final VoidCallback onUsePin;

  @override
  State<AppLockScreen> createState() => _AppLockScreenState();
}

class _AppLockScreenState extends State<AppLockScreen> {
  bool _isAsking = false;

  Future<void> _ask() async {
    if (_isAsking) return;
    setState(() => _isAsking = true);
    await widget.onUnlock();
    if (mounted) setState(() => _isAsking = false);
  }

  String? _message(BuildContext context) => switch (widget.problem) {
    null => null,
    AppLockProblem.pinMissing => context.l10n.appPinMissing,
    AppLockProblem.interrupted => context.l10n.appLockInterrupted,
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.anchor;
    final l10n = context.l10n;
    final message = _message(context);
    return Scaffold(
      backgroundColor: colors.appPage,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(
              horizontal: AnchorTokens.space32,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const AnchorLogo(size: AnchorLogo.heading),
                const SizedBox(height: AnchorTokens.space24),
                Text(
                  l10n.appLockTitle,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: AnchorTokens.space8),
                Text(
                  message ?? l10n.appLockSubtitle,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: message == null
                        ? colors.appMuted
                        : colors.statusDanger,
                  ),
                ),
                const SizedBox(height: AnchorTokens.space24),
                AppButton(
                  label: l10n.appPinUsePin,
                  icon: _isAsking ? null : LucideIcons.hash,
                  hasShadow: true,
                  onPressed: _isAsking ? null : widget.onUsePin,
                ),
                const SizedBox(height: AnchorTokens.space8),
                AppButton(
                  label: _isAsking ? l10n.appLockAsking : l10n.appLockUnlock,
                  kind: AppButtonKind.secondary,
                  icon: _isAsking ? null : LucideIcons.fingerprint,
                  onPressed: _isAsking ? null : _ask,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
