import 'package:flutter/material.dart';

/// Colours that encode meaning (session type, achievement category, rarity,
/// border name), not theme. Deliberately raw and not skinned; permitted in
/// CLAUDE.md's Raw hex rule. Values are moved here unchanged.

/// Workout hues, keyed by workout_category.
const Map<String, Color> workoutCategoryColors = {
  'strength': Color(0xFF8FA8FF),
  'cardio': Color(0xFFF4806F),
  'hiit': Color(0xFFF59EC0),
  'yoga': Color(0xFFC49BFF),
  'outside': Color(0xFF50C878),
  'sports': Color(0xFFF2B93B),
  'swimming': Color(0xFF4FC3D9),
  'cycling': Color(0xFF5FA396),
  'martial_arts': Color(0xFFB88A5A),
  'recovery': Color(0xFFB9CFC3),
};

/// Free-text workout_type (normalised: trimmed, lower-case) to category.
const Map<String, String> _workoutTypeAliases = {
  'strength': 'strength',
  'leg day': 'strength',
  'legs': 'strength',
  'lower body': 'strength',
  'upper body': 'strength',
  'full body': 'strength',
  'weights': 'strength',
  'buddy workout': 'strength',
  'cardio': 'cardio',
  'hiit': 'hiit',
  'yoga': 'yoga',
  'yoga / stretch': 'yoga',
  'other': 'recovery',
  'check-in': 'recovery',
};

/// The one workout colour lookup. A known [category] wins; otherwise [type]
/// is matched against the alias list; otherwise the neutral recovery colour.
Color workoutColor({String? category, String? type}) {
  final byCategory = workoutCategoryColors[category];
  if (byCategory != null) return byCategory;
  final alias = _workoutTypeAliases[type?.trim().toLowerCase()];
  return workoutCategoryColors[alias] ?? workoutCategoryColors['recovery']!;
}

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
