import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import 'scene_colors.dart';

/// The one switch between the two looks of [GlassCard]: real blur, or the same
/// card without blur and a little more solid.
///
/// Off after the test of 29 Dec 2026 (Pixel 7a, 90 Hz, release build): while
/// swiping buddies, three blurred cards put about 1.6 % of frames over budget
/// against 0.9 % without. No difference while swiping tabs. Blur was measured
/// inside a BackdropGroup around Home's body; it needs one again if turned on.
const bool kGlassBlur = false;

/// The card that lies on Home's mountain scene. Dark on every skin: what is on
/// it takes [nightColors] or [SceneColors], never the skin's ink.
class GlassCard extends StatelessWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = EdgeInsets.zero,
    this.margin = EdgeInsets.zero,
    this.radius = const BorderRadius.all(Radius.circular(24)),
    this.blur = kGlassBlur,
  });

  final Widget child;
  final EdgeInsets padding;
  final EdgeInsets margin;
  final BorderRadius radius;
  final bool blur;

  @override
  Widget build(BuildContext context) {
    final card = DecoratedBox(
      decoration: BoxDecoration(
        color: SceneColors.glass.withValues(alpha: blur ? 0.52 : 0.80),
        borderRadius: radius,
      ),
      child: Padding(padding: padding, child: child),
    );
    return Padding(
      padding: margin,
      child: CustomPaint(
        painter: _GlassShadow(radius),
        foregroundPainter: _GlassEdge(radius),
        child: blur
            ? ClipRRect(
                borderRadius: radius,
                child: BackdropFilter.grouped(
                  filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                  child: card,
                ),
              )
            : card,
      ),
    );
  }
}

/// 0 8 24. Only outside the card: a BoxShadow also fills the space under it,
/// which would darken the glass.
class _GlassShadow extends CustomPainter {
  const _GlassShadow(this.radius);

  final BorderRadius radius;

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
        card.shift(const Offset(0, 8)),
        Paint()
          ..color = SceneColors.glassShadow
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_GlassShadow old) => old.radius != radius;
}

/// The 1 px rim, and the bright line just inside its top.
class _GlassEdge extends CustomPainter {
  const _GlassEdge(this.radius);

  final BorderRadius radius;

  @override
  void paint(Canvas canvas, Size size) {
    final card = radius.toRRect(Offset.zero & size);
    final inner = card.deflate(1);
    canvas
      ..drawDRRect(card, inner, Paint()..color = SceneColors.glassEdge)
      ..drawPath(
        Path.combine(
          PathOperation.difference,
          Path()..addRRect(inner),
          Path()..addRRect(inner.shift(const Offset(0, 1))),
        ),
        Paint()..color = SceneColors.glassShine,
      );
  }

  @override
  bool shouldRepaint(_GlassEdge old) => old.radius != radius;
}
