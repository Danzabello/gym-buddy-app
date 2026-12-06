import 'package:flutter/material.dart';
import 'dart:ui' show PictureRecorder;
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/home/home_doodles.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';

void main() {
  test('14 doodles, small size, fixed tilt, light corners kept clear', () {
    expect(kHomeDoodles, hasLength(14));
    expect(DoodleShape.values.every((s) => kHomeDoodles.any((d) => d.shape == s)), isTrue);
    for (final d in kHomeDoodles) {
      expect(d.size, inInclusiveRange(26, 36));
      expect(d.rotation.abs(), inInclusiveRange(1, 15));
      expect(d.x, inInclusiveRange(0, 1));
      // top-right corner (coins, settings, bell) and the band above the bar
      expect(d.x > 0.6 && d.y < 0.15, isFalse, reason: '$d');
      expect(d.y, lessThan(0.88), reason: '$d');
    }
  });

  for (final (name, palette) in [
    ('Emerald Ink', AccentPalette.emeraldInk),
    ('Signal Blue (light)', AccentPalette.signalBlue),
  ]) {
    for (final size in const [Size(320, 568), Size(1024, 1366)]) {
      testWidgets('$name at ${size.width}x${size.height}, largest font', (t) async {
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final theme = AppTheme.fromAccent(palette);
        await t.pumpWidget(MaterialApp(
          theme: theme,
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(3)),
            child: const Scaffold(body: HomeDoodles()),
          ),
        ));
        expect(t.takeException(), isNull);
        final paint = t.widget<CustomPaint>(find.descendant(
            of: find.byType(HomeDoodles), matching: find.byType(CustomPaint)));
        final painter = paint.painter! as HomeDoodlePainter;
        expect(painter.ink, theme.extension<AppColors>()!.info);
        expect(find.descendant(of: find.byType(HomeDoodles), matching: find.byType(RepaintBoundary)),
            findsOneWidget);
      });
    }
  }

  test('painter is a no-op on an empty canvas', () {
    final rec = PictureRecorder();
    HomeDoodlePainter(const Color(0xFF5FA396)).paint(Canvas(rec), Size.zero);
    rec.endRecording();
  });
}
