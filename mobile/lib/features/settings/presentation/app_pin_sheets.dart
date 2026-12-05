import 'package:flutter/material.dart';

import '../../../core/motion/haptics.dart';
import '../../../core/theme/context_extensions.dart';
import '../../../core/theme/tokens/anchor_tokens.dart';
import '../../../core/widgets/anchor_sheet.dart';
import '../../../l10n/l10n.dart';
import '../domain/app_pin.dart';
import 'app_pin_screen.dart';

/// Asks for the PIN that is saved, and answers true only when it was right.
///
/// The keys stay disabled while the wait after too many wrong PINs runs, so
/// the sheet cannot be used to guess faster than the cover.
Future<bool> showVerifyPinSheet(BuildContext context, {String? title}) async {
  final label = title ?? context.l10n.appPinEnterCurrent;
  final result = await showAnchorSheet<bool>(
    context,
    semanticLabel: label,
    builder: (_) => _VerifyPinSheet(title: label),
  );
  return result ?? false;
}

/// Asks for a new PIN twice and answers it, or null when the person left.
Future<AppPin?> showCreatePinSheet(BuildContext context, {String? title}) {
  final label = title ?? context.l10n.appPinCreateTitle;
  return showAnchorSheet<AppPin>(
    context,
    semanticLabel: label,
    builder: (_) => _CreatePinSheet(title: label),
  );
}

/// Asks for the current PIN, then a new one twice.
///
/// Answers the new PIN, or null when the person left or the current one was
/// wrong.
Future<AppPin?> showChangePinSheet(BuildContext context) async {
  final isVerified = await showVerifyPinSheet(context);
  if (!isVerified || !context.mounted) return null;
  return showCreatePinSheet(context, title: context.l10n.appPinChangeTitle);
}

class _VerifyPinSheet extends StatelessWidget {
  const _VerifyPinSheet({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SheetHeader(title: title, showDone: true),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AnchorTokens.space16,
            AnchorTokens.space8,
            AnchorTokens.space16,
            AnchorTokens.space24,
          ),
          child: AppPinPad(
            subtitle: context.l10n.appPinSubtitle,
            onAccepted: () async {
              if (context.mounted) Navigator.of(context).pop(true);
            },
          ),
        ),
      ],
    );
  }
}

class _CreatePinSheet extends StatefulWidget {
  const _CreatePinSheet({required this.title});

  final String title;

  @override
  State<_CreatePinSheet> createState() => _CreatePinSheetState();
}

class _CreatePinSheetState extends State<_CreatePinSheet> {
  /// The first entry, while the person repeats it.
  AppPin? _first;

  /// Bumping this makes a new entry widget, which clears the dots.
  int _entry = 0;
  bool _isMismatch = false;

  void _complete(AppPin pin) {
    final first = _first;
    if (first == null) {
      setState(() {
        _first = pin;
        _isMismatch = false;
        _entry++;
      });
      return;
    }
    if (first != pin) {
      Haptics.warning();
      setState(() {
        _first = null;
        _isMismatch = true;
        _entry++;
      });
      return;
    }
    Haptics.success();
    Navigator.of(context).pop(pin);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.anchor;
    final isRepeat = _first != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SheetHeader(
          title: isRepeat ? l10n.appPinConfirmTitle : widget.title,
          subtitle: isRepeat ? null : l10n.appPinCreateSubtitle,
          showDone: true,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AnchorTokens.space16,
            AnchorTokens.space8,
            AnchorTokens.space16,
            AnchorTokens.space24,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_isMismatch) ...[
                Text(
                  l10n.appPinMismatch,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colors.statusDanger,
                  ),
                ),
                const SizedBox(height: AnchorTokens.space24),
              ],
              AppPinEntry(key: ValueKey(_entry), onComplete: _complete),
            ],
          ),
        ),
      ],
    );
  }
}
