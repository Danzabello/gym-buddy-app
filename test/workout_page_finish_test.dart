import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/pages/schedule_deps.dart';
import 'package:gym_buddy_app/pages/workout_page.dart';
import 'package:gym_buddy_app/services/handshake_service.dart';
import 'package:gym_buddy_app/theme/accent_theme_provider.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/utils/app_dates.dart';
import 'package:gym_buddy_app/widgets/header_motion.dart';
import 'package:gym_buddy_app/widgets/live_event_toast.dart';
import 'package:gym_buddy_app/widgets/streak_complete_sheet.dart';
import 'package:gym_buddy_app/widgets/workout_celebration.dart';
import 'package:gym_buddy_app/widgets/workout_schedule_card.dart' show Person;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_supabase_instance.dart';

const _me = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';

/// Finish on the workout page with the real follow-ups (TeamStreakService's
/// applyFinishResult, which Home shares), the real celebration and streak sheet.
void main() {
  setUpAll(() => FakeSupabaseInstance.init(_me));

  late bool bonus, bonusFails;
  setUp(() async {
    bonus = bonusFails = false;
    await (await SharedPreferences.getInstance()).clear();
    FakeSupabaseInstance.calls.clear();
    FakeSupabaseInstance.reply = (req) {
      if (req.url.pathSegments.last != 'coin_transactions') return <Object>[];
      if (bonusFails) throw const SocketException('down');
      return [if (bonus) {'id': 'c1'}];
    };
  });

  Future<void> settle(WidgetTester t, [int tenths = 10]) async {
    for (var i = 0; i < tenths; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  /// Opens the page over a home, and finishes; [ended]: the check-in ended a break.
  Future<void> finish(WidgetTester t, {bool ended = false}) async {
    final now = DateTime.now().toUtc();
    String ago(int minutes) => now.subtract(Duration(minutes: minutes)).toIso8601String();
    final deps = ScheduleDeps(
      svc: HandshakeService(rpc: (fn, _) async => switch (fn) {
            'get_workout_card' => {
                'state': 'goal_reached',
                'invites': <Object>[],
                'open_invite_count': 0,
                'server_now': now.toIso8601String(),
                'workout': {
                  'state': 'goal_reached',
                  'workout_id': 'w',
                  'workout_type': 'Strength',
                  'i_am_creator': true,
                  'planned_at': ago(50),
                  'window_opens_at': ago(55),
                  'planned_duration_minutes': 45,
                  'workout_started_at': ago(50),
                  'goal_at': ago(5),
                  'last_nudge_at': null,
                  'other_person': null,
                },
              },
            'finish_checkin_session' => {
                'credit_date': localTodayString(),
                'checked_in': 1,
                'break_cancelled': ended,
                'did_level_up': false,
                'new_level': 5,
                'partner_checked_in': 0,
                'teams': [
                  {'streak_id': 's1', 'team_id': 't1', 'updated': true, 'new_streak': 15, 'old_best_streak': 14, 'new_best_streak': 15},
                ],
              },
            _ => <String, dynamic>{},
          }),
      listen: (_) => () {},
      loadMe: () async => const Person(name: 'Me', avatarId: 'bear'),
      loadStreak: () async => 14,
      listIds: () async => ['w'],
      completed: (_) => const SizedBox(),
    );
    await t.pumpWidget(ChangeNotifierProvider(
      create: (_) => AccentThemeProvider(),
      child: MaterialApp(
        navigatorKey: appNavigatorKey,
        theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
        home: const Scaffold(body: Text('home')),
      ),
    ));
    unawaited(appNavigatorKey.currentState!
        .push(MaterialPageRoute<void>(builder: (_) => WorkoutPage(workoutId: 'w', deps: deps))));
    await settle(t);
    await t.tap(find.text('Finish workout'));
    for (var i = 0; i < 40 && !WorkoutCelebration.isShowing; i++) {
      await settle(t, 5);
    }
    expect(WorkoutCelebration.isShowing, isTrue);
    await settle(t);
    expect(find.byType(WorkoutPage), findsOneWidget, reason: 'it waits for the celebration');
    expect(HeaderHold.instance.active, isTrue);
    expect(find.byType(LiveEventToastCard), findsNothing);
  }

  Future<void> expectClosed(WidgetTester t) async {
    await settle(t);
    expect(find.byType(WorkoutPage), findsNothing);
    expect(find.text('home'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(HeaderHold.instance.active, isFalse);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  }

  testWidgets('a normal check-in: the celebration, then the page closes, nothing else', (t) async {
    await finish(t);
    WorkoutCelebration.hide();
    for (var i = 0; i < 10; i++) {
      await settle(t, 1);
      expect(find.byType(LiveEventToastCard), findsNothing);
      expect(find.byType(StreakCompleteSheet), findsNothing);
    }
    await expectClosed(t);
  });

  testWidgets('a normal check-in that completes the day with a buddy: the streak sheet in between', (t) async {
    bonus = true;
    await finish(t);
    expect(find.byType(StreakCompleteSheet), findsNothing);
    WorkoutCelebration.hide();
    await settle(t);
    expect(find.byType(StreakCompleteSheet), findsOneWidget);
    expect(find.byType(LiveEventToastCard), findsNothing);
    expect(find.byType(WorkoutPage), findsOneWidget);
    Navigator.of(t.element(find.byType(StreakCompleteSheet))).pop();
    await expectClosed(t);
  });

  testWidgets('it still celebrates when the partner bonus cannot be read', (t) async {
    bonusFails = true;
    await finish(t);
    WorkoutCelebration.hide();
    await settle(t);
    expect(find.byType(StreakCompleteSheet), findsNothing);
    await expectClosed(t);
  });

  testWidgets('a check-in that ended a break: the toast, once the celebration has closed', (t) async {
    await finish(t, ended: true);
    WorkoutCelebration.hide();
    await settle(t, 6);
    expect(find.text('You checked in', findRichText: true), findsOneWidget);
    expect(find.text('Your break day is back'), findsOneWidget);
    await expectClosed(t);
  });
}
