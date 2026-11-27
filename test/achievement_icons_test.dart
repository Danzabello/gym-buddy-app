import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/theme/achievement_icons.dart';

void main() {
  test('every category maps to its icon', () {
    const expected = {
      'streak': Icons.local_fire_department_rounded,
      'workout': Icons.fitness_center_rounded,
      'coop': Icons.handshake_rounded,
      'social': Icons.group_rounded,
      'milestone': Icons.military_tech_rounded,
      'prestige': Icons.diamond_rounded,
      'loyalty': Icons.shield_rounded,
      'fun': Icons.casino_rounded,
      'avatar_unlock': Icons.face_rounded,
    };
    expected.forEach((k, v) => expect(achievementCategoryIcon(k), v, reason: k));
  });

  test('unknown or null category gives the trophy', () {
    expect(achievementCategoryIcon(null), Icons.emoji_events_rounded);
    expect(achievementCategoryIcon('nope'), Icons.emoji_events_rounded);
  });
}
