import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/home/auto_checkin.dart';
import 'package:gym_buddy_app/home_screen.dart';
import 'package:gym_buddy_app/services/achievement_service.dart';
import 'package:gym_buddy_app/services/team_streak_service.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/avatars/animated_coach_max.dart';
import 'package:gym_buddy_app/widgets/workout_celebration.dart';

// p2e-repeat-fix: the second and later solo sessions of a day (Step 0 in
// dev/p2e_repeat_fix_report.md).

class _World {
  _World(this.t, this.now);
  final WidgetTester t;
  DateTime now;
  String? kept;
  int opens = 0;

  // The dashboard's gate as it stands after a credited check-in today.
  bool screenFree = true;

  late final store =
      AutoCheckInStore(read: () async => kept, write: (k) async => kept = k);

  AutoCheckIn gate() => AutoCheckIn(
        canOpen: () => autoCheckInFree(
            screenFree: screenFree, loading: false, checkingIn: false, crediting: false),
        open: () async {
          opens++;
          return true;
        },
        store: store,
        now: () => now,
      );

  Future<void> wait(Duration d) async {
    now = now.add(d);
    await t.pump(d);
  }

  Map<String, dynamic> session(String id, Duration ago, {int goal = 30}) => {
        'id': id,
        'started_at': now.subtract(ago).toUtc().toIso8601String(),
        'planned_duration': goal,
      };
}

TeamStreak _coach(int current) => TeamStreak(
      id: 's1',
      teamId: 't1',
      teamName: 'Coach Max',
      teamEmoji: '',
      currentStreak: current,
      longestStreak: current,
      lastWorkoutDate: null,
      isCoachMaxTeam: true,
      members: const [],
      todayCheckIns: const [],
    );

Future<BuildContext> _app(WidgetTester t, {bool reduce = false}) async {
  late BuildContext ctx;
  await t.pumpWidget(MaterialApp(
    theme: AppTheme.dark,
    builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(disableAnimations: reduce), child: child!),
    home: Builder(builder: (c) {
      ctx = c;
      return const Scaffold();
    }),
  ));
  return ctx;
}

dynamic _painter(WidgetTester t) => t
    .widget<CustomPaint>(find.descendant(
        of: find.byType(AnimatedCoachMax), matching: find.byType(CustomPaint)))
    .painter;

Future<List<AchievementUnlockResult>> _none(
        {required int durationMinutes, required String workoutType}) async =>
    const [];

/// Plays one home card from [result] to its end: whether the flame flared
/// (scale and sparks) and whether its number ever ticked.
Future<({bool flared, bool ticked, int? number})> _card(
    WidgetTester t, BuildContext ctx, Map<String, dynamic> result) async {
  final done = celebrateHomeCheckIn(ctx, result,
      type: 'Cardio', minutes: 30, elapsedMinutes: 31, refresh: () async {}, achievements: _none);
  await t.pump();
  var flared = false, ticked = false;
  int? number;
  for (var ms = 0; ms < 3600; ms += 50) {
    await t.pump(const Duration(milliseconds: 50));
    final p = _painter(t);
    final f = streakFlameAt(p.t as double, p.streak as int, p.previousStreak as int?);
    flared |= f.scale > 1.2 && f.burst > 0;
    ticked |= f.old != null;
    number = f.number;
  }
  WorkoutCelebration.hide();
  await t.pump();
  await t.pump(const Duration(seconds: 1));
  await done;
  return (flared: flared, ticked: ticked, number: number);
}

void main() {
  tearDown(WorkoutCelebration.hide);

  testWidgets('two solo sessions the same day: both auto-open at the goal', (t) async {
    final w = _World(t, DateTime.utc(2026, 12, 5, 9));
    final g = w.gate();
    await g.arm('u', w.session('a', const Duration(minutes: 30)));
    await t.pump(Duration.zero);
    expect(w.opens, 1, reason: 'first session at its goal');
    g.sessionEnded(); // finished and credited: checked in today from here on
    await g.arm('u', null);

    await w.wait(const Duration(hours: 2));
    await g.arm('u', w.session('b', Duration.zero));
    await w.wait(const Duration(minutes: 30));
    expect(w.opens, 2, reason: 'second session the same day');
    g.dispose();
  });

  testWidgets('a new session id is always eligible, even on the same start second', (t) async {
    final w = _World(t, DateTime.utc(2026, 12, 5, 9));
    final g = w.gate();
    final a = w.session('a', const Duration(minutes: 30));
    await g.arm('u', a);
    await t.pump(Duration.zero);
    g.sheetClosed();
    await g.arm('u', {...a, 'id': 'b'});
    await t.pump(Duration.zero);
    expect(w.opens, 2);
    g.dispose();
  });

  testWidgets('started before midnight, finished after: it still opens', (t) async {
    final w = _World(t, DateTime(2026, 12, 4, 23, 50));
    final g = w.gate();
    await g.arm('u', w.session('a', Duration.zero));
    await w.wait(const Duration(minutes: 30)); // goal at 00:20, the next local day
    expect(w.opens, 1);
    g.dispose();
  });

  testWidgets('dismissed without finishing, relaunch: not again; a new session does', (t) async {
    final w = _World(t, DateTime.utc(2026, 12, 5, 9));
    var g = w.gate();
    final a = w.session('a', const Duration(minutes: 30));
    await g.arm('u', a);
    await t.pump(Duration.zero);
    g.sheetClosed(); // dismissed, session still running
    g.dispose();

    g = w.gate(); // relaunch
    await g.arm('u', a);
    await t.pump(Duration.zero);
    expect(w.opens, 1, reason: 'the dismissed session stays dismissed');

    g.sessionEnded(); // then cancelled: the stale flag goes
    expect(w.kept, isEmpty);
    await g.arm('u', w.session('b', const Duration(minutes: 30)));
    await t.pump(Duration.zero);
    expect(w.opens, 2, reason: 'a new session opens');
    g.dispose();
  });

  test('the dashboard gate has no per-day check: checked in today never blocks', () {
    final src = File('lib/home/dashboard_page.dart').readAsStringSync();
    final free = src.substring(src.indexOf('bool _autoCheckInFree() =>'));
    expect(free.substring(0, free.indexOf(';')), isNot(contains('_hasCheckedInToday')));
  });

  testWidgets('three cards the same day: all flare and spark, only the confirmed rise ticks',
      (t) async {
    final ctx = await _app(t);
    final first = {'success': true, 'teams_updated': 1, 'streak': 4, 'streak_before': 3};
    final again = repeatCheckInResult([_coach(4)]);
    expect(again['success'], isTrue, reason: 'a repeat session still gets its card');
    expect(again['teams_updated'], 0);
    for (final (i, r) in [first, again, again].indexed) {
      final c = await _card(t, ctx, r);
      expect(c.flared, isTrue, reason: 'card ${i + 1} flares');
      expect(c.ticked, i == 0, reason: 'card ${i + 1} ticks only on the rise');
      expect(c.number, 4);
    }
  });

  testWidgets('a session from before midnight finished after: the card flares', (t) async {
    final ctx = await _app(t);
    // Credited to the start day, which had no check-in: a real rise.
    final c = await _card(t, ctx, {'success': true, 'teams_updated': 1, 'streak': 1, 'streak_before': 0});
    expect((c.flared, c.ticked, c.number), (true, true, 1));
  });

  testWidgets('Remove animations: the final number still, no flare', (t) async {
    final ctx = await _app(t, reduce: true);
    final c = await _card(t, ctx, repeatCheckInResult([_coach(9)]));
    expect((c.flared, c.ticked, c.number), (false, false, 9));
  });

  test('checkInAllTeams no longer drops a repeat session without a card', () {
    final src = File('lib/services/team_streak_service.dart').readAsStringSync();
    expect(src, isNot(contains("'success': false, 'message': 'Already checked in today!'")));
    expect(src, contains('return repeatCheckInResult(streaks);'));
  });
}
