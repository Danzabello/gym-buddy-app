import 'package:flutter/material.dart';

import 'buddy_painter.dart';
import 'buddy_scene_shapes.dart';
import 'mountain_scene.dart';
import 'scene_colors.dart';

/// More than 50 buddies: the named five on their constellation, and round them
/// a small star (in today) or a dot (not yet) on [kStarSlots] for the others.
class StarsPainter extends NamedPainter {
  StarsPainter({
    required super.buddies,
    required super.from,
    required super.to,
    required super.fade,
    required super.nameStyle,
    required super.textScaler,
    required super.pixelRatio,
  });

  static final _big = svgPath(kBigStar), _dim = svgPath(kDimStar), _small = svgPath(kSmallStar);
  static final _line = () {
    final line = Path()..addPolygon([for (final (x, y) in kConstellation) Offset(x, y)], false);
    final dashes = Path();
    for (final m in line.computeMetrics()) {
      for (var d = 0.0; d < m.length; d += 7) {
        dashes.addPath(m.extractPath(d, d + 2), Offset.zero);
      }
    }
    return dashes;
  }();

  @override
  List<Offset> get nameTops => [
        for (final (i, (x, y)) in kConstellation.indexed)
          if (i < to.length) Offset(x, y + 14),
      ];

  @override
  double get nameWidth => 80;

  @override
  void draw(Canvas canvas, double height) {
    Paint paint(Color colour, double opacity) => Paint()..color = colour.withValues(alpha: opacity);

    // The lights of the named first, so none falls on a neighbour.
    for (final (i, (x, y)) in kConstellation.indexed) {
      if (i < to.length) placeGlow(canvas, Offset(x, y), 44, lightOf(i));
    }
    for (var i = kConstellation.length; i < to.length; i++) {
      final (x, y) = kStarSlots[i - kConstellation.length];
      final (:on, :colour) = lightOf(i);
      if (on < 1) canvas.drawCircle(Offset(x, y), 1.8, paint(SceneColors.starDim, 1 - on));
      if (on == 0) continue;
      canvas
        ..drawCircle(Offset(x, y), 9, paint(colour!, .22 * on))
        ..drawPath(_small.shift(Offset(x, y)), paint(SceneColors.sunCore, on));
    }
    canvas.drawPath(
        _line,
        Paint()
          ..color = SceneColors.starLine
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5);
    for (final (i, (x, y)) in kConstellation.indexed) {
      if (i >= to.length) break;
      final (:on, :colour) = lightOf(i);
      final at = Offset(x, y);
      if (on < 1) canvas.drawPath(_dim.shift(at), paint(SceneColors.starDim, 1 - on));
      if (on == 0) continue;
      canvas
        ..drawPath(_big.shift(at), paint(SceneColors.sunCore, on))
        ..drawPath(
            _big.shift(at),
            paint(colour!, on)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.5);
    }
  }
}
