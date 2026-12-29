import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'mountain_scene.dart';
import 'scene_colors.dart';

/// The symbols of Home's calendar and breaks (dev/home_mountain_spec.md).
enum HomeSymbol {
  /// Checked in.
  flame,

  /// Today, not done yet.
  flameOutline,

  /// A day to come, or one we could not load.
  flameFaint,

  /// A break.
  shield,

  /// Forgotten.
  logs,
}

/// Shapes in the spec's own words, in a 48 x 48 space.
const _flame =
    'M24 9C30 17 34.5 21 34.5 28A10.5 10.5 0 0 1 13.5 28C13.5 23 16.5 20 18.5 17C19.5 20 21 21.5 22.5 21.5C24 18 23 13 24 9Z';
const _core = 'M24 24C27 28 29 29.5 29 32.5A5 5 0 0 1 19 32.5C19 29.5 22 28 24 24Z';
const _shield =
    'M24 2.5C30 7 36.5 8.5 42.5 8.5V23C42.5 34.5 34.5 42 24 46C13.5 42 5.5 34.5 5.5 23V8.5C11.5 8.5 18 7 24 2.5Z';
const _smoke = 'M24 27C20.5 23.5 27.5 21 24 17C21.5 14 25 12 24 9';

const _whole = Rect.fromLTWH(0, 0, 48, 48);
const _day = Rect.fromLTRB(11, 7, 37, 40);
const _rightHalf = Rect.fromLTRB(24, 0, 48, 48);

/// One symbol, for the eye only: whoever shows it says what it means. The
/// shield fills a square of [width]; the day symbols are cropped, 28 x 36.
class HomeSymbolIcon extends StatelessWidget {
  const HomeSymbolIcon.shield({super.key, this.width = 38}) : symbol = HomeSymbol.shield;
  const HomeSymbolIcon.day(this.symbol, {super.key})
      : width = symbol == HomeSymbol.shield ? 38 : 28;

  final HomeSymbol symbol;
  final double width;

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size(width, symbol == HomeSymbol.shield ? width : 36),
        painter: _SymbolPainter(symbol),
      );
}

class _SymbolPainter extends CustomPainter {
  const _SymbolPainter(this.symbol);

  final HomeSymbol symbol;

  @override
  void paint(Canvas canvas, Size size) {
    final box = symbol == HomeSymbol.shield ? _whole : _day;
    final scale = (size.width / box.width).clamp(0.0, size.height / box.height);
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..scale(scale)
      ..translate(-box.center.dx, -box.center.dy);
    switch (symbol) {
      case HomeSymbol.flame:
        final flame = svgPath(_flame);
        canvas
          ..drawPath(
              flame,
              Paint()
                ..shader = ui.Gradient.linear(
                    const Offset(0, 38.5), const Offset(0, 9), SceneColors.flame, const [0, .55, 1]))
          ..save()
          ..clipPath(flame)
          ..drawRect(_rightHalf, Paint()..color = SceneColors.flameShade)
          ..restore()
          ..drawPath(svgPath(_core), Paint()..color = SceneColors.flameCore);
      case HomeSymbol.flameOutline:
        final flame = svgPath(_flame);
        canvas
          ..drawPath(flame, Paint()..color = SceneColors.flameOutlineFill)
          ..drawPath(flame, _line(SceneColors.cream, 2));
      case HomeSymbol.flameFaint:
        canvas.drawPath(svgPath(_flame), Paint()..color = SceneColors.flameFaint);
      case HomeSymbol.shield:
        final shield = svgPath(_shield), flame = svgPath(_flame);
        canvas
          ..drawPath(
              shield,
              Paint()
                ..shader = ui.Gradient.linear(
                    const Offset(0, 2.5), const Offset(0, 46), SceneColors.shield))
          ..save()
          ..clipPath(shield)
          ..drawPath(flame, Paint()..color = SceneColors.flameCore)
          ..drawPath(svgPath(_core), Paint()..color = SceneColors.flame.first)
          ..drawRect(_rightHalf, Paint()..color = SceneColors.shieldShade)
          ..restore()
          ..drawPath(shield, _line(SceneColors.cream, 3));
      case HomeSymbol.logs:
        canvas
          ..drawPath(svgPath(_smoke), _line(SceneColors.smoke, 2.2))
          ..drawLine(const Offset(15, 37), const Offset(33, 31.5), _line(SceneColors.logBack, 4.5))
          ..drawLine(const Offset(33, 37), const Offset(15, 31.5), _line(SceneColors.logFront, 4.5));
    }
    canvas.restore();
  }

  static Paint _line(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  @override
  bool shouldRepaint(_SymbolPainter old) => old.symbol != symbol;
}
