import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/widgets/midnight_background.dart';

/// The picture as in the approved mockup. That Chat and Add buddies lie on it
/// is in their own tests.
void main() {
  for (final (size, k, down) in [
    (const Size(376, 835), 1.0, 0.0),
    (const Size(752, 915), 2.0, 80.0), // x with the width, the ridges with the bottom
  ]) {
    testWidgets('the night picture on ${size.width} x ${size.height}', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(const MaterialApp(home: MidnightBackground(child: SizedBox())));

      Offset at(double x, double y) => Offset(x * k, y + down);
      const cream = Color(0xFFF8E7C9);
      final picture = paints..rect(rect: Offset.zero & size);
      for (var i = 0; i < 70; i++) {
        picture.circle(
          x: (31 + 97 * i) % 376 * k,
          y: 40.0 + (47 + 61 * i) % 520,
          radius: 0.6 + 0.35 * (i % 3),
          color: cream.withValues(alpha: 0.25 + 0.12 * (i % 4)),
        );
      }
      picture
        ..path(
          color: const Color(0xBF163A3E),
          includes: [at(190, 597), at(70, 627), at(318, 631), at(1, 834)],
          excludes: [at(190, 595), at(120, 675), at(262, 671), at(1, 698)],
        )
        ..path(
          color: const Color(0xFF0E2A2C),
          includes: [at(92, 693), at(268, 701), at(375, 834)],
          excludes: [at(92, 691), at(176, 745), at(375, 750)],
        );
      expect(find.byWidgetPredicate((w) => w is CustomPaint && w.painter is MidnightPainter), picture);
    });
  }
}
