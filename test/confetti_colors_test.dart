import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/theme/confetti_colors.dart';

// The three confetti sets are the hues the code used inline.
void main() {
  test('confetti sets keep their old hues and order', () {
    expect(confettiMain, [
      Colors.green, Colors.blue, Colors.pink,
      Colors.orange, Colors.purple, Colors.yellow,
    ]);
    expect(confettiRight, [
      Colors.red, Colors.blue, Colors.green,
      Colors.yellow, Colors.purple, Colors.orange,
    ]);
    expect(confettiTop.length, 7);
    expect(confettiTop.last, Colors.yellow);
  });
}
