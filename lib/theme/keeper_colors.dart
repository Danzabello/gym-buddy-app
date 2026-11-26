import 'package:flutter/material.dart';

/// Colours that encode meaning (session type, achievement category, rarity,
/// border name), not theme. Deliberately raw and not skinned; permitted in
/// CLAUDE.md's Raw hex rule. Values are moved here unchanged.

/// Workout-type hues on the scheduling sheets, keyed by display name.
/// MaterialColor, not Color: call sites use color[400] and withOpacity.
/// Two sets on purpose for now (see [historyTypeColors]): to be merged after
/// a mockup is approved.
const Map<String, MaterialColor> scheduleTypeColors = {
  'Strength': Colors.blue,
  'Cardio': Colors.red,
  'HIIT': Colors.orange,
  'Leg Day': Colors.purple,
  'Upper Body': Colors.teal,
  'Full Body': Colors.indigo,
  'Yoga': Colors.green,
  'Other': Colors.grey,
};

/// Workout-type hues on the history screens, keyed by lower-case type.
/// Look up with `type.toLowerCase()`, fall back to [historyTypeDefault].
final Map<String, Color> historyTypeColors = {
  'cardio': Colors.red.shade600,
  'strength': Colors.blue.shade600,
  'weights': Colors.blue.shade600,
  'legs': Colors.orange.shade600,
  'leg day': Colors.orange.shade600,
  'lower body': Colors.orange.shade600,
  'upper body': Colors.purple.shade600,
  'full body': Colors.indigo.shade600,
  'hiit': Colors.deepOrange.shade600,
  'yoga': Colors.teal.shade600,
};
final Color historyTypeDefault = Colors.green.shade600;

/// Achievement category accents (achievements page).
const Map<String, Color> achievementCategoryColors = {
  'streak': Color(0xFFF97316),
  'workout': Color(0xFF3B82F6),
  'coop': Color(0xFF10B981),
  'social': Color(0xFFA855F7),
  'milestone': Color(0xFF14B8A6),
  'prestige': Color(0xFFEC4899),
  'loyalty': Color(0xFFEF4444),
  'fun': Color(0xFFEAB308),
};
const Color achievementCategoryDefault = Color(0xFF6B7280);

/// Achievement rarity colours (unlock toast). Separate from the category
/// accents: the values differ.
const Map<String, Color> achievementToastRarityColors = {
  'uncommon': Color(0xFF2E7ABF),
  'rare': Color(0xFF7C3FC1),
  'epic': Color(0xFFC1263F),
  'legendary': Color(0xFFC8941A),
};
const Color achievementToastRarityDefault = Color(0xFF6B8C6B);

/// Avatar border colours, keyed by border name.
const Map<String, Color> borderColors = {
  'gold': Color(0xFFFBBF24),
  'purple': Color(0xFF7C3AED),
  'blue': Color(0xFF3B82F6),
  'green': Color(0xFF10B981),
  'orange': Color(0xFFF97316),
  'red': Color(0xFFEF4444),
  'pink': Color(0xFFEC4899),
  'teal': Color(0xFF14B8A6),
};
