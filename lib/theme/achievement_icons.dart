import 'package:flutter/material.dart';

/// One rounded icon per achievement category. Never null: unknown or missing
/// categories get the trophy.
IconData achievementCategoryIcon(String? category) => switch (category) {
      'streak' => Icons.local_fire_department_rounded,
      'workout' => Icons.fitness_center_rounded,
      'coop' => Icons.handshake_rounded,
      'social' => Icons.group_rounded,
      'milestone' => Icons.military_tech_rounded,
      'prestige' => Icons.diamond_rounded,
      'loyalty' => Icons.shield_rounded,
      'fun' => Icons.casino_rounded,
      'avatar_unlock' => Icons.face_rounded,
      _ => Icons.emoji_events_rounded,
    };
