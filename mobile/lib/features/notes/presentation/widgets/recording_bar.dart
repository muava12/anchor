import 'package:flutter/material.dart';

import '../../../../core/motion/springs.dart';
import '../../../../core/theme/app_typography.dart';
import '../../../../core/theme/context_extensions.dart';
import '../../../../core/theme/tokens/anchor_tokens.dart';
import '../../../../core/widgets/pressable.dart';
import '../../../../l10n/l10n.dart';

/// The bar that sits over the editor while a voice note records.
///
/// Two shapes, from the recorder design: the tall one (56) while the keyboard
/// is closed, where the level meter fills the free width, and the short one
/// (48) while the keyboard is open, where the meter gives up its room so the
/// note still has space to write in.
class RecordingBar extends StatelessWidget {
  const RecordingBar({
    super.key,
    required this.elapsed,
    required this.levels,
    required this.onPauseResume,
    required this.onStop,
    this.paused = false,
    this.compact = false,
  });

  /// How long the recording has been running.
  final Duration elapsed;

  /// Recent input levels, oldest first, each 0 (silence) to 1 (loud).
  final List<double> levels;

  final VoidCallback onPauseResume;
  final VoidCallback onStop;
  final bool paused;
  final bool compact;

  static const int meterBars = 22;

  @override
  Widget build(BuildContext context) {
    final colors = context.anchor;
    final label = paused
        ? context.l10n.recordingPaused
        : context.l10n.recordingTitle;
    final time = recordingTimeLabel(elapsed);
    return Semantics(
      container: true,
      label: context.l10n.recordingElapsed(time),
      child: Container(
        height: compact ? 48 : 56, // off-scale: the two bar heights, as drawn.
        margin: const EdgeInsets.fromLTRB(
          AnchorTokens.space16,
          0,
          AnchorTokens.space16,
          AnchorTokens.space12,
        ),
        padding: const EdgeInsets.only(
          left: AnchorTokens.space16,
          right: AnchorTokens.space6, // off-scale: 6 px, as drawn.
        ),
        decoration: BoxDecoration(
          color: colors.appSurface,
          border: Border.all(color: colors.appBorder),
          borderRadius: BorderRadius.circular(
            AnchorTokens.radius3xl,
          ), // off-scale: 20 px pill.
        ),
        child: Row(
          spacing: AnchorTokens.space12,
          children: [
            _Dot(paused: paused),
            if (compact) ...[
              _Time(text: time),
              _Label(text: label),
              const Spacer(),
            ] else
              Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _Label(text: label),
                  _Time(text: time),
                ],
              ),
            if (!compact) Expanded(child: RecordingMeter(levels: levels)),
            _PauseButton(
              size: compact
                  ? 36
                  : 44, // off-scale: 44, or 36 with the keyboard open.
              paused: paused,
              onTap: onPauseResume,
            ),
            SizedBox(
              width: compact
                  ? AnchorTokens.space8
                  : AnchorTokens.space10, // off-scale: the design draws 10 px.
            ),
            _StopButton(
              size: compact ? 36 : 44, // off-scale: the pause button's size.
              onTap: onStop,
            ),
          ],
        ),
      ),
    );
  }
}

/// Minutes and seconds, both two digits, as the recorder design draws them.
String recordingTimeLabel(Duration elapsed) {
  final minutes = elapsed.inMinutes.toString().padLeft(2, '0');
  final seconds = (elapsed.inSeconds % 60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}

/// The level meter: one bar per recent input level.
class RecordingMeter extends StatelessWidget {
  const RecordingMeter({super.key, required this.levels});

  final List<double> levels;

  static const double _minHeight = 6; // off-scale: the shortest bar, as drawn.
  static const double _maxHeight = 25; // off-scale: the tallest bar, as drawn.

  @override
  Widget build(BuildContext context) {
    final color = context.anchor.accentStrong;
    final shown = _spread(levels);
    return ExcludeSemantics(
      child: SizedBox(
        height: 28, // off-scale: the meter track, as drawn.
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final level in shown)
              AnimatedContainer(
                duration: context.motion(AnchorTokens.motionDurationPress),
                curve: AnchorTokens.motionEaseStandard,
                width: 3,
                height: _minHeight + (_maxHeight - _minHeight) * level,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(
                    AnchorTokens.space2,
                  ), // off-scale: the bars are 2 px round, as drawn.
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Exactly [RecordingBar.meterBars] levels: flat bars before the input has
  /// filled the meter, and the mean of a slice of it once it is longer.
  List<double> _spread(List<double> levels) {
    const count = RecordingBar.meterBars;
    if (levels.isEmpty) return List.filled(count, 0.05);
    return [
      for (var i = 0; i < count; i++)
        _mean(
          levels,
          (i * levels.length / count).floor(),
          ((i + 1) * levels.length / count).floor(),
        ),
    ];
  }

  double _mean(List<double> levels, int from, int to) {
    if (from >= levels.length) return 0.05;
    final start = from.clamp(0, levels.length - 1);
    final end = to.clamp(start + 1, levels.length);
    var sum = 0.0;
    for (var i = start; i < end; i++) {
      sum += levels[i];
    }
    return (sum / (end - start)).clamp(0.0, 1.0);
  }
}

/// The red dot that beats while the recording runs.
class _Dot extends StatefulWidget {
  const _Dot({required this.paused});

  final bool paused;

  @override
  State<_Dot> createState() => _DotState();
}

class _DotState extends State<_Dot> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _Dot old) {
    super.didUpdateWidget(old);
    if (old.paused != widget.paused) _sync();
  }

  void _sync() {
    final beats = !widget.paused && !context.isMotionReduced;
    if (beats && !_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    } else if (!beats) {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dot = Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(
        color: context.anchor.statusDanger,
        shape: BoxShape.circle,
      ),
    );
    return FadeTransition(
      opacity: _pulse.drive(
        Tween(
          begin: 1.0,
          end: 0.45,
        ).chain(CurveTween(curve: const Cubic(0.45, 0, 0.25, 1))),
      ),
      child: dot,
    );
  }
}

class _Label extends StatelessWidget {
  const _Label({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: AppTypography.caption.copyWith(color: context.anchor.appMuted),
      maxLines: 1,
    );
  }
}

class _Time extends StatelessWidget {
  const _Time({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: AppTypography.secondary
          .copyWith(
            fontSize: 17, // off-scale: the design's clock is 17 px.
            fontWeight: AnchorTokens.fontWeightSemibold,
            color: context.anchor.appText,
          )
          .tabular,
    );
  }
}

class _PauseButton extends StatelessWidget {
  const _PauseButton({
    required this.size,
    required this.paused,
    required this.onTap,
  });

  final double size;
  final bool paused;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.anchor;
    return Pressable(
      style: PressStyle.thumb,
      minSize: Size.square(size),
      semanticLabel: paused
          ? context.l10n.commonPlay
          : context.l10n.commonPause,
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: colors.appSubtle,
          shape: BoxShape.circle,
        ),
        child: Center(
          child: CustomPaint(
            size: Size.square(size < 40 ? 18 : 20), // off-scale: 20 or 18.
            painter: _PauseGlyphPainter(color: colors.appText, paused: paused),
          ),
        ),
      ),
    );
  }
}

class _StopButton extends StatelessWidget {
  const _StopButton({required this.size, required this.onTap});

  final double size;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.anchor;
    return Pressable(
      style: PressStyle.thumb,
      minSize: Size.square(size),
      semanticLabel: context.l10n.recordingStop,
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: colors.appText,
          shape: BoxShape.circle,
        ),
        child: Center(
          child: Container(
            width: size * 0.2,
            height: size * 0.2,
            decoration: BoxDecoration(
              color: colors.appSurface,
              borderRadius: BorderRadius.circular(size * 0.05),
            ),
          ),
        ),
      ),
    );
  }
}

/// Two bars, or a play triangle while the recording waits.
class _PauseGlyphPainter extends CustomPainter {
  const _PauseGlyphPainter({required this.color, required this.paused});

  final Color color;
  final bool paused;

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn on the icon box's 24 unit grid, as the design's glyph is.
    final unit = size.width / 24;
    final paint = Paint()..color = color;
    if (paused) {
      final path = Path()
        ..moveTo(7 * unit, 5 * unit)
        ..lineTo(19 * unit, 12 * unit)
        ..lineTo(7 * unit, 19 * unit)
        ..close();
      canvas.drawPath(path, paint);
      return;
    }
    final radius = Radius.circular(1.5 * unit);
    for (final left in [7.0, 15.0]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left * unit, 5 * unit, 2 * unit, 14 * unit),
          radius,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PauseGlyphPainter old) =>
      old.color != color || old.paused != paused;
}
