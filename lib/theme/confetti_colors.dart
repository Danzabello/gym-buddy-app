// lib/theme/confetti_colors.dart
import 'package:flutter/material.dart';

// Confetti hues, kept as the Material palette values the code used inline.
// Decoration, not a role: they do not follow the skin. The workout overlay
// mixes the three sets on purpose, so none is merged into another.

/// Dashboard cheer and the celebration's left burst.
const List<Color> confettiMain = [
  Colors.green, Colors.blue, Colors.pink,
  Colors.orange, Colors.purple, Colors.yellow,
];

/// Celebration, right burst.
const List<Color> confettiRight = [
  Colors.red, Colors.blue, Colors.green,
  Colors.yellow, Colors.purple, Colors.orange,
];

/// Celebration, top-centre burst (seven hues).
const List<Color> confettiTop = [
  Colors.green, Colors.blue, Colors.pink,
  Colors.orange, Colors.purple, Colors.red, Colors.yellow,
];
