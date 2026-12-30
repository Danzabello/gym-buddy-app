import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/home_screen.dart';
import 'package:gym_buddy_app/services/level_service.dart' show LevelInfo;
import 'package:gym_buddy_app/services/tab_refresh.dart';
import 'package:gym_buddy_app/theme/accent_theme_provider.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/utils/app_dates.dart';
import 'package:gym_buddy_app/widgets/app_header.dart';
import 'package:gym_buddy_app/widgets/header_motion.dart';
import 'package:gym_buddy_app/widgets/live_event_toast.dart';
import 'package:gym_buddy_app/widgets/schedule_workout_sheet.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import 'package:timezone/data/latest.dart' as tzdata;

import 'support/fake_supabase_instance.dart';
import 'support/roboto.dart';

const _me = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';

/// Step 8 of the Buddies tab changed three things Home shares: the header, the
/// schedule sheet and what a live check-in sets off. The pictures and numbers
/// here were taken from the code before that change (912716d): at normal text
/// size Home must stay as it was.
void main() {
  tzdata.initializeTimeZones();
  setUpAll(() async {
    await loadRoboto();
    await (FontLoader('MaterialIcons')
          ..addFont(File('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf')
              .readAsBytes()
              .then((b) => ByteData.sublistView(b))))
        .load();
    await FakeSupabaseInstance.init(_me);
  });

  setUp(() async {
    await (await SharedPreferences.getInstance()).clear();
    HeaderMotion.session = null;
    for (final r in tabRefresh.values) {
      r
        ..stale = false
        ..dirty = false;
    }
    FakeSupabaseInstance.calls.clear();
    FakeSupabaseInstance.reply = (req) => switch (req.url.pathSegments.last) {
          'get_user_streaks' => [
              {
                'team_id': 't1',
                'streak_id': 'ssam',
                'team_name': 'Team Sam',
                'team_emoji': 'x',
                'current_streak': 14,
                'best_streak': 14,
                'members': [
                  {'user_id': _me, 'display_name': 'Me'},
                  {'user_id': 'sam', 'display_name': 'Sam'},
                ],
                'today_check_ins': <Object>[],
              },
            ],
          'get_my_profile' => {
              'current_weekly_goal': 2,
              'timezone': 'Europe/Dublin',
              'xp': 335,
              'level': 5,
              'coin_balance': 45,
            },
          'level_definitions' => {'xp_required': 550, 'title': 'x'},
          'user_profiles' => {'avatar_id': 'lion'},
          'weekly_break_plans' => {'id': 'p'}, // no plan dialog over Home
          'get_pending_notice' => null,
          _ => <Object>[],
        };
  });

  void phone(WidgetTester t) {
    t.view.physicalSize = const Size(376, 835);
    t.view.devicePixelRatio = 1;
    const bars = FakeViewPadding(top: 41, bottom: 86);
    t.view.padding = bars;
    t.view.viewPadding = bars;
    addTearDown(t.view.reset);
  }

  Future<void> settle(WidgetTester t, [int tenths = 20]) async {
    // Never pumpAndSettle: Coach Max animates for as long as he is focused.
    for (var i = 0; i < tenths; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> openHome(WidgetTester t, {DateTime? now}) async {
    phone(t);
    final motion = HeaderMotion(const TestVSync());
    final avatar = ValueNotifier<String?>(null);
    await t.pumpWidget(ChangeNotifierProvider(
      create: (_) => AccentThemeProvider(),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: AppHeaderScope(
          motion: motion,
          avatarId: avatar,
          onAvatarTap: () {},
          onCoinsTap: () {},
          child: DashboardPage(
              headerMotion: motion, headerAvatar: avatar, clock: () => now ?? DateTime.now()),
        ),
      ),
    ));
    await settle(t);
  }

  Future<void> close(WidgetTester t) async {
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  }

  testWidgets('Home with its header looks the same', (t) async {
    await openHome(t, now: DateTime(2026, 3, 11, 12));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/home_1x.png'));
    await close(t);
  });

  testWidgets('the header with a level and coins looks the same', (t) async {
    phone(t);
    final motion = HeaderMotion(const TestVSync())
      ..init(
          LevelInfo(
              level: 7, title: 'x', currentXp: 1030, xpForThisLevel: 1000, xpForNextLevel: 1100, //
              xpIntoCurrentLevel: 30, xpNeededForNext: 100, progressPercent: .3),
          120, sweep: false);
    addTearDown(motion.dispose);
    await t.pumpWidget(ChangeNotifierProvider(
      create: (_) => AccentThemeProvider(),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
        home: AppHeaderScope(
          motion: motion,
          avatarId: ValueNotifier(null),
          onAvatarTap: () {},
          onCoinsTap: () {},
          child: const Scaffold(
            body: SafeArea(
              child: Column(children: [
                AppHeader(title: 'x', actions: [
                  HeaderCircleButton(icon: Icons.search),
                  HeaderCircleButton(icon: Icons.notifications),
                ]),
              ]),
            ),
          ),
        ),
      ),
    ));
    await t.pump();
    await expectLater(find.byType(AppHeader), matchesGoldenFile('goldens/app_header_1x.png'));
    await close(t);
  });

  testWidgets('a live check-in: Home shows it and reads what it did', (t) async {
    LiveEventToast.dashboardTabActive = true;
    addTearDown(() => LiveEventToast.dashboardTabActive = false);
    shownTab.value = AppTab.dashboard;
    addTearDown(() => shownTab.value = null);
    await openHome(t);
    FakeSupabaseInstance.calls.clear();
    final asked = tabRefresh[AppTab.friends]!.now.value;
    // ignore: invalid_use_of_internal_member
    Supabase.instance.client.getChannels().lastWhere((c) => c.topic.endsWith('dashboard_checkins')).trigger('postgres_changes', {
      'event': 'INSERT',
      'eventType': 'INSERT',
      'schema': 'public',
      'table': 'daily_team_checkins',
      'commit_timestamp': DateTime.now().toIso8601String(),
      'errors': null,
      'old': <String, dynamic>{},
      'new': {'team_streak_id': 'ssam', 'user_id': 'sam', 'check_in_date': localTodayString()},
    });
    await settle(t, 10);
    expect(find.textContaining('just checked in', findRichText: true), findsOneWidget);
    expect(FakeSupabaseInstance.targets, unorderedEquals([
      'get_my_profile', 'get_my_profile', 'level_definitions', 'level_definitions', //
    ]));
    expect({for (final e in tabRefresh.entries) if (e.value.stale) e.key}, {AppTab.friends});
    expect({for (final e in tabRefresh.entries) if (e.value.dirty) e.key}, {AppTab.profile});
    // New in step 8: a Buddies tab that is open loads at once.
    expect(tabRefresh[AppTab.friends]!.now.value, asked + 1);
    await settle(t, 40);
    await close(t);
  });

  testWidgets('the schedule sheet: every part has its old place and size', (t) async {
    phone(t);
    await t.pumpWidget(ChangeNotifierProvider(
      create: (_) => AccentThemeProvider(),
      child: MaterialApp(
        theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => ScheduleWorkoutSheet.show(context, buddyId: 'sam', buddyName: 'Sam'),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    String at(Finder f) {
      final r = t.getRect(f);
      return [r.left, r.top, r.width, r.height].map((v) => v.toStringAsFixed(1)).join(' ');
    }

    final sheet = find.byType(ScheduleWorkoutSheet);
    Finder text(String s) => find.descendant(of: sheet, matching: find.text(s));
    Finder icon(IconData i) => find.descendant(of: sheet, matching: find.byIcon(i)).last;
    Finder box(String s, Type type) => find.ancestor(of: text(s), matching: find.byType(type)).first;
    // Left, top, width, height.
    expect(at(text('Date')), '69.0 468.0 23.6 16.0');
    expect(at(text('Today')), '69.0 484.0 38.7 20.0');
    expect(at(text('Time')), '245.0 468.0 25.7 16.0');
    expect(at(text('30m')), '21.0 594.0 74.0 20.0');
    expect(at(text('45m')), '105.0 594.0 74.0 20.0');
    expect(at(text('Custom')), '299.6 594.5 46.8 19.0');
    expect(at(text('Send Invite to Sam')), '133.6 676.0 136.7 23.0');
    expect(at(icon(Icons.calendar_today)), '37.0 476.0 20.0 20.0');
    expect(at(icon(Icons.access_time)), '213.0 476.0 20.0 20.0');
    expect(at(icon(Icons.edit)), '281.6 597.0 14.0 14.0');
    expect(at(icon(Icons.send)), '105.6 677.5 20.0 20.0');
    expect(at(box('Date', Container)), '20.0 451.0 160.0 70.0');
    expect(at(box('Time', Container)), '196.0 451.0 160.0 70.0');
    expect(at(box('Custom', AnimatedContainer)), '272.0 581.5 84.0 45.0');
    expect(at(find.byType(ElevatedButton)), '20.0 660.0 336.0 55.0');
    await close(t);
  });
}
