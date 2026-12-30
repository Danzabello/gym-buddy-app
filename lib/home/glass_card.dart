import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';

import 'scene_colors.dart';

/// The card that lies on Home's mountain scene. Dark on every skin: what is on
/// it takes [nightColors] or [SceneColors], never the skin's ink. No blur behind
/// it: on the Pixel 7a that missed more frames (test of 29 Dec 2026).
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.margin = EdgeInsets.zero,
    this.radius = const BorderRadius.all(Radius.circular(24)),
    this.edge = SceneColors.glassEdge,
    this.dashed = false,
  });

  final Widget child;
  final EdgeInsets padding;
  final EdgeInsets margin;
  final BorderRadius radius;
  /// The rim's colour, and whether it is dashed.
  final Color edge;
  final bool dashed;

  @override
  Widget build(BuildContext context) => Padding(
        padding: margin,
        child: CustomPaint(
          painter: GlassShadow(radius),
          foregroundPainter: GlassEdge(radius, color: edge, dashed: dashed),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: SceneColors.glass.withValues(alpha: 0.80),
              borderRadius: radius,
            ),
            child: Padding(padding: padding, child: child),
          ),
        ),
      );
}

/// 24 soft, 8 down unless [offset] says so. Only outside the card: a BoxShadow
/// also fills the space under it, which would darken the glass.
class GlassShadow extends CustomPainter {
  const GlassShadow(this.radius, {this.offset = const Offset(0, 8)});

  final BorderRadius radius;
  final Offset offset;

  @override
  void paint(Canvas canvas, Size size) {
    final card = radius.toRRect(Offset.zero & size);
    canvas
      ..save()
      ..clipPath(Path()
        ..fillType = PathFillType.evenOdd
        ..addRect((Offset.zero & size).inflate(48))
        ..addRRect(card))
      ..drawRRect(
        card.shift(offset),
        Paint()
          ..color = SceneColors.glassShadow
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(GlassShadow old) => old.radius != radius || old.offset != offset;
}

/// The 1 px rim, and the bright line just inside its top.
class GlassEdge extends CustomPainter {
  const GlassEdge(this.radius, {this.color = SceneColors.glassEdge, this.dashed = false});

  final BorderRadius radius;
  final Color color;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final card = radius.toRRect(Offset.zero & size);
    final inner = card.deflate(1);
    if (dashed) {
      drawDashes(canvas, Path()..addRRect(card.deflate(0.5)), color: color, width: 1);
    } else {
      canvas.drawDRRect(card, inner, Paint()..color = color);
    }
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRRect(inner),
        Path()..addRRect(inner.shift(const Offset(0, 1))),
      ),
      Paint()..color = SceneColors.glassShine,
    );
  }

  @override
  bool shouldRepaint(GlassEdge old) =>
      old.radius != radius || old.color != color || old.dashed != dashed;
}

/// Draws the closed [path] in dashes and gaps of about 6 each.
void drawDashes(Canvas canvas, Path path, {required Color color, required double width}) {
  final paint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..color = color;
  final PathMetric edge = path.computeMetrics().single;
  final step = edge.length / (edge.length / 12).round();
  for (var at = 0.0; at < edge.length - 1; at += step) {
    canvas.drawPath(edge.extractPath(at, at + step / 2), paint);
  }
}
