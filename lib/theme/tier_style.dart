import 'package:flutter/material.dart';

/// The Profile screen's level tier: its colour drives the chip, the level
/// badge, the XP arc, the Achievements bar and the background glow, rings and
/// spirals. Raw hex is allowed in this file (CLAUDE.md, Rules).
class TierStyle {
  final int tier;
  final Color color;
  final IconData icon;
  const TierStyle(this.tier, this.color, this.icon);

  /// Only the top tier draws a solid chip; the others are outlined.
  bool get solid => tier == 7;
}

/// Same level bands the old level badge gradient used.
TierStyle tierForLevel(int level) {
  if (level >= 91) return const TierStyle(7, Color(0xFFF2B93B), Icons.emoji_events_rounded);
  if (level >= 76) return const TierStyle(6, Color(0xFFF2B93B), Icons.workspace_premium_rounded);
  if (level >= 56) return const TierStyle(5, Color(0xFFF59EC0), Icons.star_rounded);
  if (level >= 46) return const TierStyle(4, Color(0xFFC49BFF), Icons.local_fire_department_rounded);
  if (level >= 26) return const TierStyle(3, Color(0xFF8FA8FF), Icons.shield_rounded);
  if (level >= 11) return const TierStyle(2, Color(0xFF4FC3D9), Icons.bolt_rounded);
  return const TierStyle(1, Color(0xFF50C878), Icons.eco_rounded);
}
