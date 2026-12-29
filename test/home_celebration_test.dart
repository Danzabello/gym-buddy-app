import 'dart:async';
import 'dart:io';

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

  var refreshes = 0;
  Future<void> refresh() async => refreshes++;

  setUp(() {
    asked.clear();
    refreshes = 0;
  });
  tearDown(WorkoutCelebration.hide);

  testWidgets('a home check-in opens the solo card, then asks for achievements',
      (t) async {
    final ctx = await _app(t);
    final done = celebrateHomeCheckIn(ctx, {'teams_updated': 1},
        type: 'Cardio', minutes: 45, elapsedMinutes: 62, refresh: refresh, achievements: lookup);
    await t.pump();

    expect(WorkoutCelebration.isShowing, isTrue);
    await t.pump(const Duration(seconds: 3));
    expect(find.byType(AnimatedCoachMax), findsOneWidget);
    // Headline from the elapsed 62, not the planned 45.
    expect(find.textContaining('Incredible'), findsOneWidget);
    expect(find.textContaining('Great workout with'), findsNothing);
    expect(find.byType(Dialog), findsNothing);
    expect(asked, isEmpty, reason: 'achievements wait for the card');

    await _close(t);
    await done;
    expect(asked, [(45, 'Cardio')]);
  });

  testWidgets('the card gets the streak and its count before', (t) async {
    final ctx = await _app(t);
    final done = celebrateHomeCheckIn(
        ctx, {'teams_updated': 1, 'streak': 8, 'streak_before': 7},
        type: 'Cardio', minutes: 45, elapsedMinutes: 62, refresh: refresh, achievements: lookup);
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    final dynamic p = t
        .widget<CustomPaint>(find.descendant(
            of: find.byType(AnimatedCoachMax), matching: find.byType(CustomPaint)))
        .painter;
    expect((p.streak, p.previousStreak), (8, 7));
    expect(refreshes, 1, reason: 'one quiet refresh behind the card');
    await _close(t);
    await done;
    expect(refreshes, 1);
  });

  testWidgets('no team updated: the card, and no achievement lookup', (t) async {
    final ctx = await _app(t);
    final done = celebrateHomeCheckIn(ctx, {'teams_updated': 0},
        type: 'Cardio', minutes: 45, elapsedMinutes: 62, refresh: refresh, achievements: lookup);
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
        type: 'Cardio', minutes: 45, elapsedMinutes: 62, refresh: refresh, achievements: lookup);
    await t.pump(const Duration(seconds: 3));
    expect(find.byType(AnimatedCoachMax), findsOneWidget);
    expect(asked, isEmpty);
    await _close(t);
    await first;
    await second;
  });

  testWidgets('the card does not wait for the refresh, which runs once',
      (t) async {
    final ctx = await _app(t);
    final gate = Completer<void>();
    var calls = 0;
    var finished = false;
    final done = celebrateHomeCheckIn(ctx, {'teams_updated': 1},
        type: 'Cardio',
        minutes: 45,
        elapsedMinutes: 62,
        refresh: () {
          calls++;
          return gate.future;
        },
        achievements: lookup)
      ..then((_) => finished = true);
    await t.pump();
    expect(WorkoutCelebration.isShowing, isTrue);
    expect(calls, 1, reason: 'started as the card opens');

    await _close(t);
    expect(asked, hasLength(1), reason: 'toasts do not wait for the refresh');
    expect(finished, isFalse, reason: 'the header hold outlasts the refresh');
    gate.complete();
    await done;
    expect(calls, 1, reason: 'nothing reloads after the toasts');
  });

  test('both check-in sites refresh once, quietly', () {
    final src = File('lib/home/dashboard_page.dart').readAsStringSync();
    expect('refresh: _refreshAfterCheckIn'.allMatches(src).length, 2);
    expect(src, matches(r'_refreshAfterCheckIn\(\) =>\s+_loadStreakData\(showLoading: false\);'));
    // The only way into the skeleton is behind showLoading.
    expect('_isLoading = true'.allMatches(src).length, 2); // field and load
    expect(src, contains('if (mounted) setState(() => _isLoading = true);'));
    // From a credited check-in to the card, and on to the return: no reload.
    final paths = RegExp(
            r"result\['success'\] == true\) \{.*?return result\['partner_bonus_earned'\]",
            dotAll: true)
        .allMatches(src)
        .toList();
    expect(paths, hasLength(2));
    for (final p in paths) {
      expect(p[0], isNot(contains('_loadStreakData')));
    }
    expect(src, isNot(contains('completed == true')));
    // No second timer while crediting; checked in before the card can close.
    expect(src, contains('if (_crediting) return;'));
    expect('_crediting = true;'.allMatches(src).length, 2);
    expect(src, contains('creditedDays.stream.listen(_markCheckedIn)'));
    final finish = File('lib/services/team_streak_service.dart').readAsStringSync();
    expect('> 0) creditedDays.add(creditDate);'.allMatches(finish).length, 1);
    expect(finish.indexOf('creditedDays.add(creditDate)'), lessThan(finish.indexOf('await _afterStreakUpdate(')),
        reason: 'before the follow-up reads');
  });

  test('the wheel jumps within its lap to keep the focused buddy', () {
    expect(wheelPageFor(1000, 5, 0), 1000);
    expect(wheelPageFor(1002, 5, 4), 1004);
    expect(wheelPageFor(1004, 5, 1), 1001);
  });

  test('the dashboard owns no confetti and both check-in sites use the card',
      () {
    final src = File('lib/home/dashboard_page.dart').readAsStringSync();
    expect(src, isNot(contains('Confetti')));
    expect('await celebrateHomeCheckIn('.allMatches(src).length, 2);
  });
}
