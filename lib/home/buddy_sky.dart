import 'package:flutter/material.dart';

import 'buddy_mock_data.dart';
import 'mountain_scene.dart';
import 'scene_colors.dart';

/// The sky of Buddies: Home's by the clock, but with the mockup's own night,
/// and its small stars where the buddies are not stars themselves.
class BuddySkyPainter extends ScenePainter {
  const BuddySkyPainter(this.sky, {required this.stars});
  final SceneSky sky;
  final bool stars;

  static const _night = Rect.fromLTWH(0, 0, 412, 470);

  @override
  void draw(Canvas canvas, double height) {
    if (sky == SceneSky.night) {
      canvas.drawRect(_night, downPaint(_night, SceneColors.buddiesNight, const [0, .6, 1]));
    } else {
      SkyPainter(sky).draw(canvas, height);
    }
    if (!stars || sky.stars == 0) return;
    for (final (x, y, radius, opacity) in kMockSkyStars) {
      canvas.drawCircle(
          Offset(x, y), radius, Paint()..color = SceneColors.cream.withValues(alpha: opacity * sky.stars));
    }
  }

  @override
  bool shouldRepaint(BuddySkyPainter old) => old.sky != sky || old.stars != stars;
}
