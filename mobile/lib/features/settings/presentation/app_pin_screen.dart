import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../core/motion/haptics.dart';
import '../../../core/motion/springs.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/theme/context_extensions.dart';
import '../../../core/theme/tokens/anchor_tokens.dart';
import '../../../core/widgets/anchor_logo.dart';
import '../../../core/widgets/pressable.dart';
import '../../../l10n/l10n.dart';
import '../domain/app_pin.dart';
import '../domain/app_pin_attempts.dart';
import 'app_pin_controller.dart';

/// The cover's PIN step: Anchor's own PIN pad, drawn like the cover itself.
///
/// It is used instead of the system sheet, so the notes never wait on the
/// device's fingerprint dialog.
class AppPinScreen extends ConsumerWidget {
  const AppPinScreen({
    super.key,
    required this.onUnlocked,
    required this.onForgotPin,
  });

  final Future<void> Function() onUnlocked;
  final VoidCallback onForgotPin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.anchor;
    final l10n = context.l10n;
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
                AppPinPad(
                  title: l10n.appPinTitle,
                  subtitle: l10n.appPinSubtitle,
                  onAccepted: onUnlocked,
                  footer: Pressable(
                    style: PressStyle.plain,
                    semanticLabel: l10n.appPinForgot,
                    onTap: onForgotPin,
                    child: Padding(
                      padding: const EdgeInsets.all(AnchorTokens.space8),
                      child: Text(
                        l10n.appPinForgot,
                        style: AppTypography.secondary.copyWith(
                          fontWeight: FontWeight.w600,
                          color: colors.appMuted,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The pad that checks a PIN: dots, the keys, the tries it has left.
///
/// The attempts and their wait come from [appPinControllerProvider], so the
/// cover and the settings sheets share one rule.
class AppPinPad extends ConsumerStatefulWidget {
  const AppPinPad({
    super.key,
    required this.onAccepted,
    this.title,
    this.subtitle,
    this.footer,
  });

  /// The right PIN was typed.
  final Future<void> Function() onAccepted;

  final String? title;
  final String? subtitle;
  final Widget? footer;

  @override
  ConsumerState<AppPinPad> createState() => _AppPinPadState();
}

class _AppPinPadState extends ConsumerState<AppPinPad> {
  /// Bumping this makes a new entry widget, which clears the dots.
  int _entry = 0;
  bool _wasWrong = false;
  bool _isChecking = false;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    // A pad that opens while the wait runs must count it down at once.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncTicker();
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  AppPinAttempts get _attempts =>
      ref.read(appPinControllerProvider).value?.attempts ??
      const AppPinAttempts();

  bool get _isLocked => _attempts.isLocked(DateTime.now());

  void _syncTicker() {
    if (!_isLocked) {
      _ticker?.cancel();
      _ticker = null;
      return;
    }
    _ticker ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (!_isLocked) {
        _ticker?.cancel();
        _ticker = null;
        setState(() => _wasWrong = false);
        return;
      }
      setState(() {});
    });
  }

  Future<void> _submit(AppPin pin) async {
    if (_isChecking || _isLocked) return;
    setState(() {
      _isChecking = true;
      _wasWrong = false;
    });
    final accepted = await ref
        .read(appPinControllerProvider.notifier)
        .verify(pin);
    if (!mounted) return;
    if (accepted) {
      Haptics.success();
      setState(() => _isChecking = false);
      await widget.onAccepted();
      return;
    }
    Haptics.warning();
    setState(() {
      _isChecking = false;
      _wasWrong = true;
      _entry++;
    });
    _syncTicker();
  }

  /// The line under the dots: the wait, the tries left, or the subtitle.
  String? _status(BuildContext context, AppPinAttempts attempts) {
    final l10n = context.l10n;
    final wait = attempts.waitAt(DateTime.now());
    if (wait != null) {
      final seconds = (wait.inMilliseconds / 1000).ceil().clamp(1, 3600);
      return l10n.appPinLockedOut(seconds);
    }
    if (!_wasWrong) return widget.subtitle;
    return attempts.triesLeft > 0
        ? l10n.appPinWrongTriesLeft(attempts.triesLeft)
        : l10n.appPinWrong;
  }

  @override
  Widget build(BuildContext context) {
    // Redraw when the saved tries arrive, and start or stop the countdown
    // then, so a pad that opens during the wait counts it down at once.
    final attempts =
        ref.watch(appPinControllerProvider).value?.attempts ??
        const AppPinAttempts();
    ref.listen(appPinControllerProvider, (previous, next) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncTicker();
      });
    });
    final colors = context.anchor;
    final status = _status(context, attempts);
    final isProblem = _wasWrong || attempts.isLocked(DateTime.now());
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.title case final title?)
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        if (widget.title != null) const SizedBox(height: AnchorTokens.space8),
        if (status != null)
          Text(
            status,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: isProblem ? colors.statusDanger : colors.appMuted,
            ),
          ),
        const SizedBox(height: AnchorTokens.space24),
        AppPinEntry(
          key: ValueKey(_entry),
          enabled: !_isLocked && !_isChecking,
          onComplete: _submit,
        ),
        if (widget.footer case final footer?) ...[
          const SizedBox(height: AnchorTokens.space16),
          footer,
        ],
      ],
    );
  }
}

/// Four dots and the keys that fill them. No system keyboard.
class AppPinEntry extends StatefulWidget {
  const AppPinEntry({
    super.key,
    required this.onComplete,
    this.enabled = true,
  });

  /// Called once four digits are typed, with the dots still full.
  ///
  /// A new instance, or a new key, clears them.
  final void Function(AppPin pin) onComplete;

  final bool enabled;

  @override
  State<AppPinEntry> createState() => _AppPinEntryState();
}

class _AppPinEntryState extends State<AppPinEntry> {
  String _digits = '';

  void _type(int digit) {
    if (!widget.enabled || _digits.length >= AppPin.length) return;
    Haptics.selection();
    setState(() => _digits += '$digit');
    if (_digits.length < AppPin.length) return;
    final pin = AppPin.tryParse(_digits);
    if (pin != null) widget.onComplete(pin);
  }

  void _backspace() {
    if (!widget.enabled || _digits.isEmpty) return;
    Haptics.selection();
    setState(() => _digits = _digits.substring(0, _digits.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        PinDots(filled: _digits.length),
        const SizedBox(height: AnchorTokens.space32),
        PinKeypad(
          enabled: widget.enabled,
          onDigit: _type,
          onBackspace: _backspace,
        ),
      ],
    );
  }
}

/// Four dots, filled from the left as digits are typed.
class PinDots extends StatelessWidget {
  const PinDots({super.key, required this.filled});

  final int filled;

  @override
  Widget build(BuildContext context) {
    final colors = context.anchor;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: AnchorTokens.space16,
      children: [
        for (var index = 0; index < AppPin.length; index++)
          AnimatedContainer(
            duration: context.motion(AnchorTokens.motionDurationHover),
            width: 14, // off-scale: a dot, not a control
            height: 14, // off-scale: as above
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: index < filled ? colors.appText : colors.appSubtle,
              border: Border.all(
                width: 1,
                color: index < filled ? colors.appText : colors.appBorder,
              ),
            ),
          ),
      ],
    );
  }
}

/// The keys: 1 to 9, then 0 and a backspace.
class PinKeypad extends StatelessWidget {
  const PinKeypad({
    super.key,
    required this.onDigit,
    required this.onBackspace,
    this.enabled = true,
  });

  final void Function(int digit) onDigit;
  final VoidCallback onBackspace;
  final bool enabled;

  /// Bigger than a control, so a thumb finds the key. The scale stops at
  /// 48, which is too small for a keypad.
  static const double _key = 64; // off-scale: a keypad key

  Widget _digit(BuildContext context, int digit) {
    final colors = context.anchor;
    return _Key(
      onTap: enabled ? () => onDigit(digit) : null,
      semanticLabel: '$digit',
      child: Text(
        '$digit',
        style: AppTypography.navTitle.copyWith(
          color: colors.appText,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.anchor;
    final rows = <List<Widget>>[
      for (var row = 0; row < 3; row++)
        [
          for (var column = 0; column < 3; column++)
            _digit(context, row * 3 + column + 1),
        ],
      [
        const SizedBox(width: _key),
        _digit(context, 0),
        _Key(
          onTap: enabled ? onBackspace : null,
          semanticLabel: context.l10n.appPinDelete,
          child: Icon(
            LucideIcons.delete,
            size: AnchorTokens.sizeIconLarge,
            color: colors.appText,
          ),
        ),
      ],
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final row in rows) ...[
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: AnchorTokens.space16,
            children: row,
          ),
          if (!identical(row, rows.last))
            const SizedBox(height: AnchorTokens.space12),
        ],
      ],
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({
    required this.onTap,
    required this.semanticLabel,
    required this.child,
  });

  final VoidCallback? onTap;
  final String semanticLabel;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.anchor;
    return Pressable(
      style: PressStyle.barButton,
      onTap: onTap,
      semanticLabel: semanticLabel,
      tintRadius: BorderRadius.circular(AnchorTokens.radiusPill),
      child: Container(
        width: PinKeypad._key,
        height: PinKeypad._key,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: colors.appSubtle,
        ),
        child: Opacity(
          opacity: onTap == null ? DisabledOpacity.button : 1,
          child: child,
        ),
      ),
    );
  }
}
