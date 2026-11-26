import 'dart:math' as math;

import 'package:flutter/animation.dart';
import 'package:flutter/rendering.dart';

/// The Profile screen's background: a glow and six rings on the avatar, and
/// two spirals placed as fractions of the screen (from a 390x844 design).
/// Sizes scale with screen width / 390. [egg] (0 to 1 over 4.4 s) drives the
/// rare trace-and-spin; it is the only thing that repaints this layer.
class ProfileBackdropPainter extends CustomPainter {
  final Color color;
  final Offset avatarCentre;
  final Animation<double> egg;

  ProfileBackdropPainter({required this.color, required this.avatarCentre, required this.egg})
      : super(repaint: egg);

  static const _rings = [78.0, 108.0, 138.0, 168.0, 198.0, 228.0];
  static const _ringOpacity = [.22, .16, .11, .07, .045, .025];
  static const _samples = 130;
  static const eggSeconds = 4.4;
  static const _drawSeconds = 2.0;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 390;

    final glowRadius = _rings.last * s;
    canvas.drawCircle(
      avatarCentre,
      glowRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [color.withValues(alpha: .3), color.withValues(alpha: 0)],
          stops: const [0, .66],
        ).createShader(Rect.fromCircle(center: avatarCentre, radius: glowRadius)),
    );

    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (var i = 0; i < _rings.length; i++) {
      canvas.drawCircle(avatarCentre, _rings[i] * s, ring..color = color.withValues(alpha: _ringOpacity[i]));
    }

    final v = egg.value;
    final elapsed = v * eggSeconds;
    final spin = 2 * math.pi * Curves.easeInOut.transform(v);
    final big = _spiral(Offset(size.width * 335 / 390, size.height * 640 / 844), 8.5, 20, 0 + spin, s);
    final small = _spiral(Offset(size.width * 50 / 390, size.height * 300 / 844), 6, 15, 1.5 + spin, s);
    _stroke(canvas, big, _samples, 1.6, .17);
    _stroke(canvas, small, _samples, 1.6, .11);

    if (v > 0 && v < 1) {
      final n = (_samples * math.min(1.0, elapsed / _drawSeconds)).ceil();
      final opacity = elapsed <= _drawSeconds
          ? .9
          : .9 * (1 - (elapsed - _drawSeconds) / (eggSeconds - _drawSeconds));
      _stroke(canvas, big, n, 2.8, opacity);
      _stroke(canvas, small, n, 2.2, opacity);
    }
  }

  /// r = 3 + t*k, sampled [_samples] times from t = 0 to [tMax].
  List<Offset> _spiral(Offset c, double k, double tMax, double rot, double s) => [
        for (var i = 0; i < _samples; i++)
          () {
            final t = tMax * i / (_samples - 1);
            final r = (3 + t * k) * s;
            return Offset(c.dx + r * math.cos(t + rot), c.dy + r * math.sin(t + rot));
          }(),
      ];

  void _stroke(Canvas canvas, List<Offset> pts, int n, double width, double opacity) {
    if (n < 2 || opacity <= 0) return;
    final path = Path()..moveTo(pts[0].dx, pts[0].dy);
    for (var i = 1; i < n; i++) {
      path.lineTo(pts[i].dx, pts[i].dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color.withValues(alpha: opacity),
    );
  }

  @override
  bool shouldRepaint(ProfileBackdropPainter old) =>
      old.color != color || old.avatarCentre != avatarCentre || old.egg != egg;
}
