import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:gym_buddy_app/home/buddy_wheel.dart';
import 'package:gym_buddy_app/home_screen.dart';
import 'package:gym_buddy_app/theme/accent_theme_provider.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/header_motion.dart';

import 'support/fake_supabase_instance.dart';

const _me = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const _coach = '00000000-0000-0000-0000-000000000001';

Map<String, dynamic> _team(String buddy, int streak) => {
      'team_id': 't$buddy',
      'streak_id': 's$buddy',
      'team_name': 'Team $buddy',
      'team_emoji': 'x',
      'current_streak': streak,
      'best_streak': streak,
      'is_coach_max_team': buddy == _coach,
      'members': [
        {'user_id': _me, 'display_name': 'Me'},
        {'user_id': buddy, 'display_name': buddy},
      ],
      'today_check_ins': <Object>[],
    };

/// Wheel: [Sam, Coach Max, Add buddy].
final _one = [_team('sam', 14), _team(_coach, 9)];

/// Wheel: [Sam, Jo, Alex, Coach Max].
final _three = [..._one, _team('alex', 3), _team('jo', 5)];

void main() {
  var teams = _one;
  var declared = true;
  Completer<void>? hold; // holds the streak read, so a frame draws mid-load

  setUpAll(() => FakeSupabaseInstance.init(_me));
  setUp(() {
    teams = _one;
    hold = null;
    declared = true;
    FakeSupabaseInstance.reply = (req) => switch (req.url.pathSegments.last) {
          'get_user_streaks' =>
            hold == null ? teams : hold!.future.then((_) => teams),
          'get_my_profile' => {'preferred_streak_sort': null, 'current_weekly_goal': 2},
          'declare_break_day' => {'success': declared},
          _ => <Object>[],
        };
  });

  Future<void> settle(WidgetTester t) async {
    // Never pumpAndSettle: Coach Max animates for as long as he is focused.
    for (var i = 0; i < 20; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  PageController wheel(WidgetTester t) =>
      t.widget<BuddyWheel>(find.byType(BuddyWheel)).controller;

  Future<void> open(WidgetTester t) async {
    t.view.physicalSize = const Size(600, 2000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final motion = HeaderMotion(const TestVSync());
    final avatar = ValueNotifier<String?>(null);
    await t.pumpWidget(ChangeNotifierProvider(
      create: (_) => AccentThemeProvider(),
      child: MaterialApp(
        theme: ThemeData(extensions: [AppColors.fromAccent(AccentPalette.emeraldInk)]),
        home: DashboardPage(headerMotion: motion, headerAvatar: avatar),
      ),
    ));
    await settle(t);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  }

  Future<void> focus(WidgetTester t, int page) async {
    wheel(t).jumpToPage(page);
    await settle(t);
  }

  /// Declaring a break day reloads the dashboard without asking it to keep the
  /// focus, as most of the page's reloads do.
  Future<void> reload(WidgetTester t) async {
    await t.tap(find.text('2 breaks left'));
    await settle(t);
    await t.tap(find.text('Yes, take a break'));
    await settle(t);
  }

  void expectFocused(WidgetTester t, {required int streak, required int slot, required int of}) {
    expect(find.text('$streak day streak'), findsOneWidget, reason: 'number');
    expect(wheel(t).page!.round() % of, slot, reason: 'wheel');
  }

  testWidgets('a reload keeps Coach Max on both the wheel and the card', (t) async {
    await open(t);
    await focus(t, 10081);
    expectFocused(t, streak: 9, slot: 1, of: 3);

    await reload(t);

    expectFocused(t, streak: 9, slot: 1, of: 3);
    await close(t);
  });

  testWidgets('more buddies: the wheel moves to where Coach Max went', (t) async {
    await open(t);
    await focus(t, 10081);
    teams = _three;

    await reload(t);

    expectFocused(t, streak: 9, slot: 3, of: 4);
    await close(t);
  });

  testWidgets('same slot, more buddies: the wheel stays on the card\'s buddy', (t) async {
    await open(t);
    // Slot 0 of 3, but slot 3 (Coach Max) of 4.
    await focus(t, 10083);
    teams = _three;

    await reload(t);

    expectFocused(t, streak: 14, slot: 0, of: 4);
    await close(t);
  });

  testWidgets('no focused streak (Add buddy): the card follows the wheel', (t) async {
    await open(t);
    await focus(t, 10082);
    teams = _three;

    await reload(t);

    // Page 10082 is slot 2 of 4: Alex.
    expectFocused(t, streak: 3, slot: 2, of: 4);
    await close(t);
  });

  testWidgets('a reload behind the skeleton reopens the wheel on Coach Max', (t) async {
    await open(t);
    await focus(t, 10081);
    teams = _three;
    hold = Completer<void>();
    declared = false; // a refused break reloads behind the skeleton

    await reload(t);
    expect(find.byType(BuddyWheel), findsNothing, reason: 'skeleton');
    hold!.complete();
    await settle(t);

    expectFocused(t, streak: 9, slot: 3, of: 4);
    await close(t);
  });
}
