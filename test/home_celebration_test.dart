import 'dart:io';

import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/home_screen.dart';
import 'package:gym_buddy_app/services/achievement_service.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/avatars/animated_coach_max.dart';
import 'package:gym_buddy_app/widgets/workout_celebration.dart';

Future<BuildContext> _app(WidgetTester t, {bool reduce = false}) async {
  late BuildContext ctx;
  await t.pumpWidget(MaterialApp(
    theme: AppTheme.dark,
    builder: (c, child) => MediaQuery(
      data: MediaQuery.of(c).copyWith(disableAnimations: reduce),
      child: child!,
    ),
    home: Builder(builder: (c) {
      ctx = c;
      return const Scaffold();
    }),
  ));
  return ctx;
}

Future<void> _close(WidgetTester t) async {
  WorkoutCelebration.hide();
  await t.pump();
  await t.pump(const Duration(seconds: 1));
  await t.pump(const Duration(seconds: 5));
}

void main() {
  final asked = <(int, String)>[];
  Future<List<AchievementUnlockResult>> lookup(
      {required int durationMinutes, required String workoutType}) async {
    asked.add((durationMinutes, workoutType));
    return const [];
  }

  setUp(asked.clear);
  tearDown(WorkoutCelebration.hide);

  testWidgets('a home check-in opens the solo card, then asks for achievements',
      (t) async {
    final ctx = await _app(t);
    final done = celebrateHomeCheckIn(ctx, {'teams_updated': 1},
        type: 'Cardio', minutes: 45, achievements: lookup);
    await t.pump();

    expect(WorkoutCelebration.isShowing, isTrue);
    await t.pump(const Duration(seconds: 3));
    expect(find.byType(AnimatedCoachMax), findsOneWidget);
    expect(find.textContaining('Great workout with'), findsNothing);
    expect(find.byType(Dialog), findsNothing);
    expect(asked, isEmpty, reason: 'achievements wait for the card');

    await _close(t);
    await done;
    expect(asked, [(45, 'Cardio')]);
  });

  testWidgets('no team updated: the card, and no achievement lookup', (t) async {
    final ctx = await _app(t);
    final done = celebrateHomeCheckIn(ctx, {'teams_updated': 0},
        type: 'Cardio', minutes: 45, achievements: lookup);
    await t.pump();
    await _close(t);
    await done;
    expect(asked, isEmpty);
  });

  testWidgets('no second card while one is showing', (t) async {
    final ctx = await _app(t);
    final first = WorkoutCelebration.show(ctx, workoutType: 'Yoga');
    await t.pump();
    final second = celebrateHomeCheckIn(ctx, {'teams_updated': 1},
        type: 'Cardio', minutes: 45, achievements: lookup);
    await t.pump(const Duration(seconds: 3));
    expect(find.byType(AnimatedCoachMax), findsOneWidget);
    expect(asked, isEmpty);
    await _close(t);
    await first;
    await second;
  });

  testWidgets('a home check-in has only the card\'s own confetti',
      (t) async {
    final ctx = await _app(t);
    final done = celebrateHomeCheckIn(
        ctx, {'teams_updated': 1},
        type: 'Cardio', minutes: 45, achievements: lookup);
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    // The card's three emitters and nothing else; no milestone dialog.
    expect(find.byType(ConfettiWidget), findsNWidgets(3));
    expect(find.byType(Dialog), findsNothing);
    await _close(t);
    await done;
  });

  test('the dashboard owns no confetti and both check-in sites use the card',
      () {
    final src = File('lib/home/dashboard_page.dart').readAsStringSync();
    expect(src, isNot(contains('Confetti')));
    expect('await celebrateHomeCheckIn('.allMatches(src).length, 2);
  });
}
