import 'package:flutter/material.dart';

import '../home/scene_colors.dart';

/// The night picture behind a whole midnight page, as Chat and Add buddies:
/// always night, and still. It goes around the Scaffold, so the keyboard does
/// not move it.
class MidnightBackground extends StatelessWidget {
  const MidnightBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
        fit: StackFit.expand,
        children: [
          const RepaintBoundary(child: CustomPaint(painter: MidnightPainter())),
          child,
        ],
      );
}

/// Drawn for 376 x 835: x scales to the width, the stars keep their distance
/// from the top and the ridges theirs from the bottom.
@visibleForTesting
class MidnightPainter extends CustomPainter {
  const MidnightPainter();

  static const _backRidge = [
    Offset(0, 700), Offset(70, 626), Offset(120, 676), Offset(190, 596), //
    Offset(262, 672), Offset(318, 630), Offset(376, 688), Offset(376, 835), Offset(0, 835),
  ];
  static const _frontRidge = [
    Offset(0, 742), Offset(92, 692), Offset(176, 746), Offset(268, 700), //
    Offset(376, 752), Offset(376, 835), Offset(0, 835),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final screen = Offset.zero & size;
    final k = size.width / 376;
    canvas.drawRect(
      screen,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: MidnightColors.sky,
        ).createShader(screen),
    );
    for (var i = 0; i < 70; i++) {
      canvas.drawCircle(
        Offset((31 + 97 * i) % 376 * k, 40 + (47 + 61 * i) % 520),
        .6 + .35 * (i % 3),
        Paint()..color = SceneColors.cream.withValues(alpha: .25 + .12 * (i % 4)),
      );
    }
    void ridge(List<Offset> points, Color color) => canvas.drawPath(
          Path()..addPolygon([for (final p in points) Offset(p.dx * k, p.dy + size.height - 835)], true),
          Paint()..color = color,
        );
    ridge(_backRidge, MidnightColors.backRidge);
    ridge(_frontRidge, MidnightColors.frontRidge);
  }

  @override
  bool shouldRepaint(MidnightPainter old) => false;
}
