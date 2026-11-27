import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/theme/keeper_colors.dart';

void main() {
  const recovery = Color(0xFFB9CFC3);

  test('all 10 categories map to their palette colour', () {
    const expected = {
      'strength': 0xFF8FA8FF, 'cardio': 0xFFF4806F, 'hiit': 0xFFF59EC0,
      'yoga': 0xFFC49BFF, 'outside': 0xFF50C878, 'sports': 0xFFF2B93B,
      'swimming': 0xFF4FC3D9, 'cycling': 0xFF5FA396,
      'martial_arts': 0xFFB88A5A, 'recovery': 0xFFB9CFC3,
    };
    expect(expected.length, 10);
    expected.forEach((k, v) => expect(workoutColor(category: k), Color(v), reason: k));
  });

  test('every alias resolves to its category', () {
    const aliases = {
      'strength': 'strength', 'leg day': 'strength', 'legs': 'strength',
      'lower body': 'strength', 'upper body': 'strength',
      'full body': 'strength', 'weights': 'strength',
      'buddy workout': 'strength', 'cardio': 'cardio', 'hiit': 'hiit',
      'yoga': 'yoga', 'yoga / stretch': 'yoga',
      'other': 'recovery', 'check-in': 'recovery',
    };
    aliases.forEach((t, c) =>
        expect(workoutColor(type: t), workoutCategoryColors[c], reason: t));
  });

  test('case and whitespace variants match', () {
    expect(workoutColor(type: '  LEG Day '), workoutCategoryColors['strength']);
    expect(workoutColor(type: 'Yoga / Stretch'), workoutCategoryColors['yoga']);
    expect(workoutColor(type: '\tHIIT\n'), workoutCategoryColors['hiit']);
  });

  test('unknown or missing input falls back to recovery, never throws', () {
    expect(workoutColor(), recovery);
    expect(workoutColor(type: 'Running'), recovery);
    expect(workoutColor(category: 'nope', type: ''), recovery);
  });

  test('unknown category falls through to the type match; known category wins', () {
    expect(workoutColor(category: 'nope', type: 'Cardio'),
        workoutCategoryColors['cardio']);
    expect(workoutColor(category: 'swimming', type: 'Cardio'),
        workoutCategoryColors['swimming']);
  });
}
