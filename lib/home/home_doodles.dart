import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Line strength of the Home background doodles: the info token at this alpha.
/// The one number to nudge on the phone (P2 Home_Background, Final).
const double kHomeDoodleStrength = 0.16;

enum DoodleShape { dumbbell, kettlebell, plate, bottle, stopwatch }

/// One doodle: shape, centre as a fraction of the screen, size in logical px,
/// rotation in degrees.
typedef Doodle = ({
  DoodleShape shape,
  double x,
  double y,
  double size,
  double rotation,
});

/// The 14 doodles of the Final board (a 340 x 756 phone), centres divided by
/// the board size. The top-right corner and the band above the bottom bar stay
/// light, as on the board.
const List<Doodle> kHomeDoodles = [
  (shape: DoodleShape.stopwatch, x: 24 / 340, y: 78 / 756, size: 28, rotation: -12),
  (shape: DoodleShape.dumbbell, x: 25 / 340, y: 145 / 756, size: 34, rotation: -6),
  (shape: DoodleShape.stopwatch, x: 310 / 340, y: 148 / 756, size: 28, rotation: 12),
  (shape: DoodleShape.dumbbell, x: 213 / 340, y: 195 / 756, size: 34, rotation: -8),
  (shape: DoodleShape.plate, x: 22 / 340, y: 250 / 756, size: 28, rotation: -10),
  (shape: DoodleShape.kettlebell, x: 34 / 340, y: 314 / 756, size: 28, rotation: 8),
  (shape: DoodleShape.bottle, x: 315 / 340, y: 311 / 756, size: 30, rotation: -8),
  (shape: DoodleShape.dumbbell, x: 147 / 340, y: 347 / 756, size: 34, rotation: 6),
  (shape: DoodleShape.plate, x: 28 / 340, y: 466 / 756, size: 28, rotation: -10),
  (shape: DoodleShape.kettlebell, x: 310 / 340, y: 470 / 756, size: 28, rotation: 8),
  (shape: DoodleShape.bottle, x: 314 / 340, y: 580 / 756, size: 28, rotation: -6),
  (shape: DoodleShape.bottle, x: 35 / 340, y: 613 / 756, size: 30, rotation: 8),
  (shape: DoodleShape.kettlebell, x: 299 / 340, y: 647 / 756, size: 30, rotation: 12),
  (shape: DoodleShape.dumbbell, x: 121 / 340, y: 659 / 756, size: 34, rotation: 6),
];

/// Home's background layer: the doodles, painted once behind a
/// RepaintBoundary. Static, so Remove animations needs nothing.
class HomeDoodles extends StatelessWidget {
  const HomeDoodles({super.key});

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: HomeDoodlePainter(AppColors.of(context).info),
        ),
      ),
    );
  }
}

class HomeDoodlePainter extends CustomPainter {
  HomeDoodlePainter(this.ink);

  /// The info token; the painter applies [kHomeDoodleStrength].
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    for (final d in kHomeDoodles) {
      final k = d.size / 64; // shapes are drawn in a 64 x 64 box
      canvas.save();
      canvas.translate(d.x * size.width, d.y * size.height);
      canvas.rotate(d.rotation * 3.141592653589793 / 180);
      canvas.scale(k);
      canvas.translate(-32, -32);
      _draw(canvas, d.shape);
      canvas.restore();
    }
  }

  Paint _pen(double alpha) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.4
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..color = ink.withValues(alpha: kHomeDoodleStrength * alpha);

  RRect _rr(double x, double y, double w, double h, double r) =>
      RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r));

  void _draw(Canvas c, DoodleShape s) {
    final p = _pen(1);
    final soft = _pen(0.5);
    switch (s) {
      case DoodleShape.dumbbell:
        c.drawRRect(_rr(6, 18, 9, 28, 3), p);
        c.drawRRect(_rr(15, 23, 6, 18, 2), p);
        c.drawRRect(_rr(43, 23, 6, 18, 2), p);
        c.drawRRect(_rr(49, 18, 9, 28, 3), p);
        c.drawLine(const Offset(21, 32), const Offset(43, 32), p);
        c.drawLine(const Offset(2, 32), const Offset(6, 32), p);
        c.drawLine(const Offset(58, 32), const Offset(62, 32), p);
        c.drawLine(const Offset(9, 25), const Offset(9, 39), soft);
      case DoodleShape.kettlebell:
        c.drawPath(
            Path()
              ..moveTo(22, 24)
              ..cubicTo(20, 6, 44, 6, 42, 24),
            p);
        c.drawPath(
            Path()
              ..moveTo(27, 25)
              ..cubicTo(26, 15, 38, 15, 37, 25),
            _pen(0.55));
        c.drawPath(
            Path()
              ..moveTo(16, 42)
              ..cubicTo(16, 31, 23, 24, 32, 24)
              ..cubicTo(41, 24, 48, 31, 48, 42)
              ..cubicTo(48, 51, 41, 57, 32, 57)
              ..cubicTo(23, 57, 16, 51, 16, 42)
              ..close(),
            p);
        c.drawPath(
            Path()
              ..moveTo(24, 44)
              ..cubicTo(26, 50, 36, 50, 40, 44),
            soft);
      case DoodleShape.plate:
        const o = Offset(32, 32);
        c.drawCircle(o, 26, p);
        c.drawCircle(o, 18, _pen(0.6));
        c.drawCircle(o, 6, p);
        c.drawLine(const Offset(32, 6), const Offset(32, 10), soft);
        c.drawLine(const Offset(32, 54), const Offset(32, 58), soft);
        c.drawLine(const Offset(6, 32), const Offset(10, 32), soft);
        c.drawLine(const Offset(54, 32), const Offset(58, 32), soft);
      case DoodleShape.bottle:
        c.drawRRect(_rr(25, 4, 14, 7, 2), p);
        c.drawPath(
            Path()
              ..moveTo(26, 11)
              ..lineTo(26, 17)
              ..cubicTo(19, 21, 18, 26, 18, 32)
              ..lineTo(18, 54)
              ..cubicTo(18, 58, 22, 60, 26, 60)
              ..lineTo(38, 60)
              ..cubicTo(42, 60, 46, 58, 46, 54)
              ..lineTo(46, 32)
              ..cubicTo(46, 26, 45, 21, 38, 17)
              ..lineTo(38, 11),
            p);
        c.drawLine(const Offset(18, 40), const Offset(46, 40), soft);
        c.drawLine(const Offset(18, 47), const Offset(46, 47), soft);
      case DoodleShape.stopwatch:
        c.drawCircle(const Offset(32, 37), 21, p);
        c.drawRRect(_rr(27, 4, 10, 6, 2), p);
        c.drawLine(const Offset(32, 10), const Offset(32, 16), p);
        c.drawLine(const Offset(32, 37), const Offset(32, 24), p);
        c.drawLine(const Offset(32, 37), const Offset(42, 42), p);
        c.drawLine(const Offset(50, 17), const Offset(54, 13), p);
    }
  }

  @override
  bool shouldRepaint(HomeDoodlePainter old) => old.ink != ink;
}
