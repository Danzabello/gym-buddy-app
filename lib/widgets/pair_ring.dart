import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'streak_badge.dart' show FlamePainter;

/// "Two halves, one ring": the left half is the viewer, the right half the
/// buddy. A half is solid once that person has checked in, faint until then.
/// The centre holds the streak; once both are in, rings of 48 px and up put a
/// flame above it. [ended] draws a dotted grey ring around 0. [semanticLabel]
/// is all a screen reader gets.
class PairRing extends StatelessWidget {
  const PairRing({
    super.key,
    required this.size,
    required this.meColor,
    required this.buddyColor,
    required this.meIn,
    required this.buddyIn,
    this.streak,
    this.ended = false,
    required this.semanticLabel,
  });

  final double size;
  final Color meColor;
  final Color buddyColor;
  final bool meIn;
  final bool buddyIn;

  /// Null leaves the number out (the small rings inside a chat).
  final int? streak;
  final bool ended;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final still = MediaQuery.disableAnimationsOf(context);
    // Smaller rings have no room for a flame and a number.
    final flame = meIn && buddyIn && !ended && size >= 48;
    final number = ended ? 0 : streak;

    // Only a half going in animates; reduced motion lands on the final state.
    Widget fill(bool isIn, Widget Function(double t) builder) =>
        TweenAnimationBuilder<double>(
          tween: Tween(end: isIn ? 1 : 0),
          duration: still || !isIn
              ? Duration.zero
              : const Duration(milliseconds: 300),
          curve: Curves.easeOut,
          builder: (_, t, __) => builder(t),
        );

    // The ring never grows with the system text size, so its number does not
    // either: it gets heavier instead.
    final largeText = MediaQuery.textScalerOf(context).scale(1) > 1;
    final label = number == null
        ? null
        : SizedBox(
            width: size * 0.6,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '$number',
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontSize: size * (flame ? 0.23 : 0.34),
                  height: 1,
                  fontWeight: largeText ? FontWeight.w900 : FontWeight.w800,
                  color: ended
                      ? c.inkMuted
                      : Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
          );

    return Semantics(
      container: true,
      label: semanticLabel,
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: size,
        child: fill(
          meIn,
          (me) => fill(
            buddyIn,
            (buddy) => CustomPaint(
              painter: _PairRingPainter(
                meColor: meColor,
                buddyColor: buddyColor,
                meFill: me,
                buddyFill: buddy,
                endedColor: ended ? c.inkMuted.withValues(alpha: 0.4) : null,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (flame) ...[
                    CustomPaint(
                      size: Size(size * 0.205, size * 0.26),
                      painter: FlamePainter(c.streakOrange),
                    ),
                    if (label != null) SizedBox(height: size * 0.03),
                  ],
                  if (label != null) label,
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PairRingPainter extends CustomPainter {
  _PairRingPainter({
    required this.meColor,
    required this.buddyColor,
    required this.meFill,
    required this.buddyFill,
    required this.endedColor,
  });

  final Color meColor;
  final Color buddyColor;
  final double meFill;
  final double buddyFill;

  /// Set: both halves are dotted in this colour.
  final Color? endedColor;

  /// Each half starts and stops this far from 12 and 6 o'clock. The round caps
  /// take back part of it, which leaves a visible gap of roughly 10 degrees.
  static const _inset = 12 * math.pi / 180;
  static const _sweep = math.pi - 2 * _inset;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width / 9;
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: size.width * 3 / 7,
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = stroke;

    // side -1 is the left half, +1 the right; both fill from the top.
    void half(double side, Color color, double fill) {
      final start = -math.pi / 2 + side * _inset;
      void arc(double from, double sweep, Color c) => canvas.drawArc(
        rect,
        start + side * from,
        side * sweep,
        false,
        paint..color = c,
      );

      final grey = endedColor;
      if (grey != null) {
        for (var i = 0; i < 7; i++) {
          arc(i * _sweep * 0.98 / 6, _sweep * 0.02, grey);
        }
        return;
      }
      arc(0, _sweep, color.withValues(alpha: 0.22));
      if (fill > 0) arc(0, _sweep * fill, color);
    }

    half(-1, meColor, meFill);
    half(1, buddyColor, buddyFill);
  }

  @override
  bool shouldRepaint(_PairRingPainter old) =>
      old.meColor != meColor ||
      old.buddyColor != buddyColor ||
      old.meFill != meFill ||
      old.buddyFill != buddyFill ||
      old.endedColor != endedColor;
}
