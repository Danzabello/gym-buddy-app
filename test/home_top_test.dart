import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:gym_buddy_app/home/buddy_wheel.dart';
import 'package:gym_buddy_app/home/check_in_button.dart';
import 'package:gym_buddy_app/home/checkin_ring.dart';
import 'package:gym_buddy_app/home/coach_box.dart';
import 'package:gym_buddy_app/home/dashboard_clock.dart';
import 'package:gym_buddy_app/home/glass_card.dart';
import 'package:gym_buddy_app/home/name_plate.dart';
import 'package:gym_buddy_app/home/on_break_sheet.dart';
import 'package:gym_buddy_app/home/scene_colors.dart';
import 'package:gym_buddy_app/home/streak_number.dart';
import 'package:gym_buddy_app/home/home_symbols.dart';
import 'package:gym_buddy_app/home/week_calendar.dart';
import 'package:gym_buddy_app/home/workout_box.dart';
import 'package:gym_buddy_app/home_screen.dart';
import 'package:gym_buddy_app/services/nickname_service.dart';
import 'package:gym_buddy_app/theme/accent_theme_provider.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/utils/app_dates.dart';
import 'package:gym_buddy_app/widgets/ai_disclosure_tag.dart';
import 'package:gym_buddy_app/widgets/app_header.dart';
import 'package:gym_buddy_app/widgets/avatars/animated_coach_max.dart';
import 'package:gym_buddy_app/widgets/buddy_profile_sheet.dart';
import 'package:gym_buddy_app/widgets/header_motion.dart';
import 'package:gym_buddy_app/widgets/live_event_toast.dart';
import 'package:gym_buddy_app/widgets/schedule_workout_sheet.dart';
import 'package:gym_buddy_app/widgets/workout_selection_modal.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import 'support/fake_supabase_instance.dart';
import 'support/roboto.dart';

const _me = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const _coach = '00000000-0000-0000-0000-000000000001';
const _violet = Color(0xFFA78BFA); // Sam's ring
const _spaced = 'Maximilian Bartholomew Featherstonehaugh'; // 40
final _solid = 'W' * 40;

Map<String, dynamic> _team(String buddy,
        {String? name, int streak = 14, List<String> inToday = const []}) =>
    {
      'team_id': 't$buddy',
      'streak_id': 's$buddy',
      'team_name': buddy == _coach ? 'Coach Max' : 'Team $buddy',
      'team_emoji': 'x',
      'current_streak': streak,
      'best_streak': streak,
      'is_coach_max_team': buddy == _coach,
      'members': [
        // Me first: my half must land on the left anyway.
        {'user_id': _me, 'display_name': 'Me'},
        {
          'user_id': buddy,
          'display_name': buddy == _coach ? 'Coach Max' : name ?? 'Sam',
          'is_coach_max': buddy == _coach,
        },
      ],
      'today_check_ins': [
        for (final id in inToday)
          {'user_id': id, 'checked_in_at': DateTime.now().toUtc().toIso8601String()},
      ],
    };

void main() {
  tzdata.initializeTimeZones();
  setUpAll(() async {
    await loadRoboto();
    await FakeSupabaseInstance.init(_me);
  });

  group('the ring and its gaps', () {
    // Free is what the phone leaves: 749 - 7 - 64 - 16 - 56 - 16 - 128 - 217.
    test('the phone: 200, 12 under the number', () {
      final r = ringLayout(376, 245);
      expect(r.size, 200);
      expect(r.above, 12);
      expect(r.above + r.size + r.below, 245);
    });
    test('the phone with the update card: about 160, and nothing left over', () {
      final r = ringLayout(376, 189);
      expect(r.size, closeTo(160, 1));
      expect(r.above, 4);
      expect(r.above + r.size + r.below, 189);
    });
    test('wide screens stop at 224, short ones at 160', () {
      expect(ringLayout(412, 600).size, closeTo(219, .5));
      expect(ringLayout(600, 600).size, 224);
      expect(ringLayout(360, 20).size, 160);
      expect(ringLayout(360, -300).size, 160);
    });
    test('extra height goes under the ring', () {
      expect(ringLayout(376, 345).above, 12);
      expect(ringLayout(376, 345).below, 133);
    });
  });

  group('who the countdown is for', () {
    DateTime at(String zone, DateTime utc) => tz.TZDateTime.from(utc, tz.getLocation(zone));
    // Dublin 21:00, New York 16:00, Istanbul 00:00 the next day.
    final evening = DateTime.utc(2026, 12, 29, 21);
    final dublin = at('Europe/Dublin', evening);

    test('only me: my midnight', () {
      expect(streakTimeLeft(streak: 3, mine: dublin), const Duration(hours: 3));
    });
    test('only my buddy: theirs, and only from their 18:00', () {
      expect(streakTimeLeft(streak: 3, buddys: at('America/New_York', evening)), isNull);
      expect(
          streakTimeLeft(
              streak: 3, buddys: at('America/New_York', evening.add(const Duration(hours: 2)))),
          const Duration(hours: 6));
    });
    test('both: the sooner midnight, whoever it belongs to', () {
      final helsinki = at('Europe/Helsinki', evening); // 23:00
      expect(streakTimeLeft(streak: 3, mine: dublin, buddys: helsinki), const Duration(hours: 1));
      expect(streakTimeLeft(streak: 3, mine: helsinki, buddys: dublin), const Duration(hours: 1));
    });
    test('both, before 18:00 for the sooner one: nothing', () {
      final noon = DateTime.utc(2026, 12, 29, 12);
      expect(
          streakTimeLeft(
              streak: 3, mine: at('Europe/Dublin', noon), buddys: at('Europe/Helsinki', noon)),
          isNull);
    });
    test('neither, or a streak of 0: nothing', () {
      expect(streakTimeLeft(streak: 3), isNull);
      expect(streakTimeLeft(streak: 0, mine: dublin, buddys: dublin), isNull);
    });
    test('no zone of my own: the phone\'s calendar', () {
      expect(streakTimeLeft(streak: 1, mine: DateTime(2026, 12, 29, 22, 30)),
          const Duration(minutes: 90));
    });
    test('hours, then minutes in the last hour', () {
      expect(timeLeftText(const Duration(hours: 3, minutes: 59)), '3 h left');
      expect(timeLeftText(const Duration(hours: 1)), '1 h left');
      expect(timeLeftText(const Duration(minutes: 59, seconds: 59)), '59 min left');
      expect(timeLeftText(const Duration(seconds: 5)), '1 min left');
      expect(timeLeftText(const Duration(hours: 1), spoken: true), '1 hour left to check in');
    });
  });

  group('on Home', () {
    late DateTime now;
    late List<Map<String, dynamic>> teams;
    late Set<String> onBreak;
    late Map<String, String> nicknames;
    late Map<String, String> zones;
    late bool meIn;
    late Object? notice;
    late Set<String> checkInDates;
    late Set<String> breakDates;
    late Set<String> failing;
    late bool declared;
    late List<Map<String, dynamic>> workouts;

    setUp(() {
      now = DateTime.utc(2026, 12, 29, 12);
      teams = [_team('sam'), _team(_coach, streak: 9)];
      onBreak = {};
      nicknames = {};
      zones = {};
      meIn = false;
      notice = null;
      checkInDates = {};
      breakDates = {};
      failing = {};
      declared = true;
      workouts = [];
      FakeSupabaseInstance.calls.clear();
      FakeSupabaseInstance.reply = (req) => switch (req.url.pathSegments.last) {
            final t when failing.contains(t) => http.Response('{"message":"no"}', 400, request: req),
            'declare_break_day' => {'success': declared},
            'get_user_streaks' => teams,
            'workouts' => workouts,
            'get_my_profile' => {
                'preferred_streak_sort': null,
                'current_weekly_goal': 2,
                'timezone': 'Europe/Dublin',
                'xp': 335,
                'level': 5,
                'coin_balance': 45,
              },
            'level_definitions' => {'xp_required': 550, 'title': 'x'},
            'user_profiles' => {'avatar_id': 'lion'},
            'get_teammate_timezones' => [
                for (final e in zones.entries) {'user_id': e.key, 'timezone': e.value},
              ],
            'friend_nicknames' => [
                for (final e in nicknames.entries) {'friend_id': e.key, 'nickname': e.value},
              ],
            'are_on_break_today' => [
                for (final id in onBreak) {'user_id': id, 'on_break': true},
              ],
            'break_day_usage' => [
                if (onBreak.contains(_me)) {'break_date': localTodayString()},
                if (req.url.queryParameters['break_date']!.startsWith('gte.'))
                  for (final d in breakDates) {'break_date': d},
              ],
            'daily_team_checkins' => [
                if (meIn) {'id': 'x', 'check_in_date': localTodayString()},
                if (req.url.queryParameters['check_in_date']?.startsWith('gte.') ?? false)
                  for (final d in checkInDates) {'id': d, 'check_in_date': d},
              ],
            'user_inventory' => [
                {'user_id': 'sam', 'shop_items': {'color_hex': '#A78BFA'}},
              ],
            'get_pending_notice' => notice,
            _ => <Object>[],
          };
    });

    Future<void> settle(WidgetTester t, [int tenths = 20]) async {
      // Never pumpAndSettle: Coach Max animates for as long as he is focused.
      for (var i = 0; i < tenths; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> open(WidgetTester t,
        {Size size = const Size(376, 835),
        double text = 1,
        bool reduce = false}) async {
      (await SharedPreferences.getInstance()).clear();
      nicknameService.refreshCache();
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      // The phone's status bar, and the nav bar as the shell reports it.
      t.view.padding = const FakeViewPadding(top: 41, bottom: 86);
      t.view.viewPadding = const FakeViewPadding(top: 41, bottom: 86);
      addTearDown(t.view.reset);
      final motion = HeaderMotion(const TestVSync());
      final avatar = ValueNotifier<String?>(null);
      await t.pumpWidget(ChangeNotifierProvider(
        create: (_) => AccentThemeProvider(),
        child: MaterialApp(
          navigatorKey: appNavigatorKey,
          theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(text), disableAnimations: reduce),
            child: child!,
          ),
          home: Builder(builder: (_) {
            final home =
                DashboardPage(headerMotion: motion, headerAvatar: avatar, clock: () => now);
            return AppHeaderScope(
              motion: motion,
              avatarId: avatar,
              onAvatarTap: () {},
              onCoinsTap: () {},
              child: home,
            );
          }),
        ),
      ));
      await settle(t);
    }

    Future<void> close(WidgetTester t) async {
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 10));
    }

    NamePlate plate(WidgetTester t) => t.widget<NamePlate>(find.byType(NamePlate));
    BuddyWheel wheel(WidgetTester t) => t.widget<BuddyWheel>(find.byType(BuddyWheel));
    Finder labelled(String label) =>
        find.byWidgetPredicate((w) => w is Semantics && w.properties.label == label);
    Rect ring(WidgetTester t) => t.getRect(find.byType(CheckInRing));
    ScrollPosition page(WidgetTester t) => t
        .state<ScrollableState>(find
            .ancestor(of: find.byType(StreakNumber), matching: find.byType(Scrollable))
            .first)
        .position;
    Future<void> goTo(WidgetTester t, int slot) async {
      wheel(t).controller.jumpToPage(10080 + slot);
      await settle(t, 5);
    }

    testWidgets('my phone: everything fits above the nav bar, in the right place', (t) async {
      await open(t);
      final top = t.getRect(find.byType(AppHeader)).bottom;
      expect(t.getRect(find.byType(StreakNumber)).top, top);
      expect(ring(t).size, const Size(200, 200));
      expect(ring(t).center.dx, 188);
      final button = t.getRect(find.byType(CheckInButton));
      expect(button, const Rect.fromLTRB(24, 678, 352, 742));
      final card = t.getRect(find
          .descendant(of: find.byType(WeekCalendar), matching: find.byType(DecoratedBox))
          .first);
      expect(card, const Rect.fromLTRB(24, 462, 352, 590));
      expect(page(t).pixels, 0);
      // The faces at the sides: 64 across, 12 from the edges, on the ring's height.
      final left = t.getRect(labelled('Add a buddy'));
      final right = t.getRect(labelled('Show Coach Max, AI coach'));
      expect(left, rectMoreOrLessEquals(Rect.fromLTWH(12, ring(t).center.dy - 32, 64, 64)));
      expect(right, rectMoreOrLessEquals(Rect.fromLTWH(300, ring(t).center.dy - 32, 64, 64)));
      // The plate hangs 14 below the ring.
      expect(t.getRect(find.byType(NamePlate)).bottom, closeTo(ring(t).bottom + 14, .01));
      await close(t);
    });

    for (final size in const [Size(376, 835), Size(412, 915), Size(360, 640), Size(360, 800), Size(800, 1280)]) {
      for (final text in [1.0, 2.0]) {
        testWidgets('${size.width.toInt()} x ${size.height.toInt()}, text x$text: no overflow',
            (t) async {
          now = DateTime.utc(2026, 12, 29, 23, 18); // 42 min
          teams = [
            _team('sam', name: _solid, streak: 1000, inToday: ['sam']),
            _team('jo', name: _spaced, streak: 1),
            _team(_coach, streak: 9),
          ];
          await open(t, size: size, text: text);
          for (var slot = 0; slot < 3; slot++) {
            await goTo(t, slot);
            expect(t.takeException(), isNull, reason: 'slot $slot');
            final r = t.getRect(find.byType(NamePlate));
            expect(r.width, lessThanOrEqualTo(text == 1 ? 280 : size.width - 48));
            expect(r.left, greaterThanOrEqualTo(24));
            expect(ring(t).width, inInclusiveRange(160, 224));
          }
          // Whatever does not fit can be scrolled to.
          page(t).jumpTo(page(t).maxScrollExtent);
          await t.pump();
          expect(t.getRect(find.byType(CheckInButton)).bottom,
              lessThanOrEqualTo(size.height - 86));
          await close(t);
        });
      }
    }

    for (final (streak, words) in [(0, '0 day streak'), (1, '1 day streak'), (1000, '1000 day streak')]) {
      testWidgets('a streak of $streak', (t) async {
        teams = [_team('sam', streak: streak), _team(_coach, streak: streak)];
        await open(t);
        expect(find.text(words), findsOneWidget);
        expect(t.getRect(find.text(words)).right, lessThanOrEqualTo(352.01));
        await close(t);
      });
    }

    testWidgets('one buddy: my half is on the left, each in their colour', (t) async {
      teams = [_team('sam', inToday: ['sam']), _team(_coach)];
      await open(t);
      final r = t.widget<CheckInRing>(find.byType(CheckInRing));
      expect(r.segmentColors, [_violet, AppColors.fromAccent(AccentPalette.emeraldInk).avatarRing]);
      expect(r.checkedIn, [true, false]); // clockwise from the top: right, then left
      expect(r.track, SceneColors.faintLine);
      expect(plate(t).name, 'Sam');
      expect(find.bySemanticsLabel('Sam, checked in today'), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      await close(t);
    });

    testWidgets('Coach Max: his colour, the AI tag in both places, no star', (t) async {
      await open(t);
      final badge = find.descendant(
          of: find.byType(BuddyWheel), matching: find.byType(AiCornerBadge));
      expect(badge, findsOneWidget, reason: 'at the side');
      expect(find.byType(AiInlinePill), findsNothing);
      await goTo(t, 1);
      expect(badge, findsNothing);
      expect(find.byType(AiInlinePill), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('^(Star|Unstar) ')), findsNothing);
      expect(t.widget<CheckInRing>(find.byType(CheckInRing)).segmentColors.first,
          SceneColors.coachMax);
      expect(find.text('9 day streak'), findsOneWidget);
      await close(t);
    });

    testWidgets('no buddies: two free places, and the invitation when one is in the middle',
        (t) async {
      teams = [_team(_coach, streak: 9)];
      await open(t);
      expect(find.bySemanticsLabel('Add a buddy'), findsNWidgets(2));
      await goTo(t, 1);
      expect(find.text('Start a streak'), findsOneWidget);
      expect(find.text('Add a buddy and climb together.'), findsOneWidget);
      expect(find.textContaining('day streak'), findsNothing);
      expect(plate(t).name, 'Add Buddy');
      expect(find.byType(CheckInRing), findsNothing);
      expect(find.bySemanticsLabel(RegExp('^(Star|Unstar) ')), findsNothing);
      expect(find.text('Check In'), findsOneWidget);
      final middle = labelled('Add a buddy').evaluate().map((e) => e.size!.width);
      expect(middle, contains(200));
      await close(t);
    });

    testWidgets('nickname wins, and a buddy on a break has a shield and no tick', (t) async {
      now = DateTime.utc(2026, 12, 29, 21);
      nicknames = {'sam': 'Sammy'};
      onBreak = {'sam'};
      meIn = true;
      teams = [_team('sam', inToday: [_me]), _team(_coach)];
      await open(t);
      expect(find.text('Sammy'), findsOneWidget);
      expect(find.bySemanticsLabel('Sammy, on a break today'), findsOneWidget);
      expect(find.descendant(of: find.byType(NamePlate), matching: find.byType(HomeSymbolIcon)),
          findsOneWidget);
      expect(find.byIcon(Icons.shield), findsNothing);
      expect(plate(t).timeLeft, isNull, reason: 'nobody needs to check in');
      await close(t);
    });

    // Dublin 21:00 for me; Sam is in Helsinki, 23:00.
    for (final (what, inToday, breaks, streak, slot, left) in [
      ('only me missing', ['sam'], <String>{}, 14, 0, '3 h left'),
      ('only my buddy missing', [_me], <String>{}, 14, 0, '1 h left'),
      ('both missing', <String>[], <String>{}, 14, 0, '1 h left'),
      ('both missing, buddy on a break', <String>[], {'sam'}, 14, 0, '3 h left'),
      ('both missing, me on a break', <String>[], {_me}, 14, 0, '1 h left'),
      ('neither missing', ['sam', _me], <String>{}, 14, 0, null),
      ('a streak of 0', <String>[], <String>{}, 0, 0, null),
      ('Coach Max, me missing', <String>[], <String>{}, 14, 1, '3 h left'),
      ('Coach Max, only he is missing', [_me], <String>{}, 14, 1, null),
    ]) {
      testWidgets('time left: $what', (t) async {
        now = DateTime.utc(2026, 12, 29, 21);
        zones = {'sam': 'Europe/Helsinki'};
        meIn = inToday.contains(_me);
        onBreak = breaks;
        teams = [
          _team('sam', streak: streak, inToday: inToday),
          _team(_coach, streak: 9, inToday: [if (meIn) _me]),
        ];
        await open(t);
        await goTo(t, slot);
        if (left == null) {
          expect(plate(t).timeLeft, isNull);
          expect(find.descendant(of: find.byType(NamePlate), matching: find.textContaining('left')),
              findsNothing);
        } else {
          expect(find.text(' · $left'), findsOneWidget);
        }
        await close(t);
      });
    }

    testWidgets('the last hour: a minute tick rebuilds the plate and not the ring', (t) async {
      now = DateTime.utc(2026, 12, 29, 23, 18);
      await open(t);
      expect(find.text(' · 42 min left'), findsOneWidget);
      final wheelBefore = wheel(t);
      final calendar = t.widget(find.byType(WeekCalendar));
      now = now.add(const Duration(minutes: 1));
      await t.pump(const Duration(minutes: 1));
      expect(find.text(' · 41 min left'), findsOneWidget);
      expect(identical(wheel(t), wheelBefore), isTrue);
      expect(identical(t.widget(find.byType(WeekCalendar)), calendar), isTrue);
      expect(find.ancestor(of: find.byType(NamePlate), matching: find.byType(ClockPart)),
          findsOneWidget);
      await close(t);
    });

    testWidgets('tapping: the star, the face, the buddy at the side', (t) async {
      await open(t);
      final star = find.bySemanticsLabel('Star Sam');
      expect(t.getSize(star), const Size(48, 48));
      // Its far corner lies past the wheel's page: it must still be the star.
      await t.tapAt(t.getRect(star).topRight + const Offset(-2, 2));
      await settle(t, 3);
      expect(FakeSupabaseInstance.targets, contains('buddy_stars'));
      expect(plate(t).name, 'Sam');

      await t.tap(find.bySemanticsLabel('Open Sam, buddy profile'));
      await settle(t, 8);
      expect(find.byType(BuddyProfileSheet), findsOneWidget);
      Navigator.of(t.element(find.byType(BuddyProfileSheet))).pop();
      await settle(t, 8);

      await t.tap(find.bySemanticsLabel('Show Coach Max, AI coach'));
      await settle(t, 8);
      expect(plate(t).name, 'Coach Max');
      expect(find.text('9 day streak'), findsOneWidget);
      await close(t);
    });

    testWidgets('a free place goes to Buddies, from the side and from the middle', (t) async {
      teams = [_team(_coach, streak: 9)];
      for (final middle in [false, true]) {
        (await SharedPreferences.getInstance()).clear();
        t.view.physicalSize = const Size(376, 835);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(ChangeNotifierProvider(
          create: (_) => AccentThemeProvider(),
          child: MaterialApp(
            theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
            home: const HomeScreen(),
          ),
        ));
        await settle(t);
        // The weekly plan dialog opens over Home in the real shell.
        if (find.byType(Dialog).evaluate().isNotEmpty) {
          Navigator.of(t.element(find.byType(Dialog))).pop();
          await settle(t, 5);
        }
        if (middle) await goTo(t, 1);
        GymBuddyNavBar bar() => t.widget<GymBuddyNavBar>(find.byType(GymBuddyNavBar));
        expect(bar().selectedIndex, 2);
        await t.tapAt(middle
            ? t.getCenter(find.byType(BuddyWheel))
            : t.getCenter(labelled('Add a buddy').first));
        await settle(t, 8);
        expect(bar().selectedIndex, 1, reason: 'middle: $middle');
        while (t.takeException() != null) {} // the Buddies tab on empty answers
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 10));
      }
    });

    testWidgets('a turned phone keeps the buddy, and the sides stay 12 from the edges', (t) async {
      await open(t, size: const Size(835, 376));
      t.takeException(); // the old loading placeholder is taller than a phone on its side
      await goTo(t, 1);
      expect(plate(t).name, 'Coach Max');
      t.view.physicalSize = const Size(376, 835);
      await settle(t, 5);
      expect(plate(t).name, 'Coach Max');
      expect(t.getRect(labelled('Show Sam')).left, closeTo(12, .01));
      await t.tap(labelled('Show Sam'));
      await settle(t, 5);
      expect(plate(t).name, 'Sam');
      await close(t);
    });

    testWidgets('a swipe on the ring goes to the next buddy', (t) async {
      await open(t);
      await t.fling(find.byType(CheckInRing), const Offset(-150, 0), 800);
      await settle(t, 10);
      expect(plate(t).name, 'Coach Max');
      await close(t);
    });

    testWidgets('reduced motion: there at once, no entrance and no ring drawing in', (t) async {
      await open(t, reduce: true);
      await t.tap(find.bySemanticsLabel('Show Coach Max, AI coach'));
      await t.pump();
      await t.pump();
      expect(plate(t).name, 'Coach Max');
      expect(wheel(t).controller.page, 10081);
      await close(t);
    });

    testWidgets('the button: Check In opens once, however often it is tapped', (t) async {
      await open(t);
      expect(find.bySemanticsLabel('Check In'), findsOneWidget);
      await t.tap(find.byType(CheckInButton));
      await t.tap(find.byType(CheckInButton));
      await t.pump();
      expect(t.widget<CheckInButton>(find.byType(CheckInButton)).busy, isTrue);
      expect(find.descendant(of: find.byType(CheckInButton), matching: find.byType(CircularProgressIndicator)),
          findsOneWidget);
      await settle(t, 10);
      expect(find.byType(WorkoutSelectionModal), findsOneWidget);
      await close(t);
    });

    testWidgets('the button: Checked In does nothing', (t) async {
      meIn = true;
      await open(t);
      expect(find.text('Checked In'), findsOneWidget);
      expect(find.textContaining('breaks left'), findsNothing);
      await t.tap(find.byType(CheckInButton));
      await settle(t, 10);
      expect(find.byType(WorkoutSelectionModal), findsNothing);
      await close(t);
    });

    testWidgets('the button: On a break is glass, and asks before it checks in', (t) async {
      onBreak = {_me};
      await open(t);
      expect(find.text('On a break'), findsOneWidget);
      expect(find.descendant(of: find.byType(CheckInButton), matching: find.byType(GlassCard)),
          findsOneWidget);
      expect(find.bySemanticsLabel('On a break. Opens options'), findsOneWidget);
      await t.tap(find.byType(CheckInButton));
      await settle(t, 10);
      expect(find.byType(WorkoutSelectionModal), findsNothing);
      await t.tap(find.descendant(of: find.byType(OnBreakSheet), matching: find.text('Check In')));
      await settle(t, 10);
      expect(find.byType(OnBreakSheet), findsNothing);
      expect(find.byType(WorkoutSelectionModal), findsOneWidget);
      await close(t);
    });

    testWidgets('the update card: a pill that moves the number and shrinks the ring', (t) async {
      notice = {
        'kind': 'own',
        'items': [
          {'id': 'n1', 'kind': 'own', 'lost_streak': 3, 'buddy_name': 'Sam'},
        ],
        'others': 2,
      };
      await open(t);
      // Checked once per app run, and again on every return.
      if (find.text('Got it').evaluate().isEmpty) {
        for (final s in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          t.binding.handleAppLifecycleStateChanged(s);
        }
        await settle(t);
      }
      await t.tap(find.text('Got it'));
      await settle(t);

      final pill = find.ancestor(
          of: find.text('You have 2 more updates'), matching: find.byType(GlassCard));
      expect(pill, findsOneWidget);
      final header = t.getRect(find.byType(AppHeader)).bottom;
      final box = t.getRect(find.descendant(of: pill, matching: find.byType(DecoratedBox)).first);
      expect(box, Rect.fromLTWH(24, header, 328, 48));
      expect(t.getRect(find.byType(StreakNumber)).top, header + 56);
      expect(ring(t).width, closeTo(160, 1.5));
      expect(t.getRect(find.byType(WeekCalendar)).top, 462);
      expect(t.getRect(find.byType(CheckInButton)).bottom, 742);

      final asked = FakeSupabaseInstance.targets.where((c) => c == 'get_pending_notice').length;
      notice = null;
      await t.tap(find.text('View'));
      await settle(t);
      expect(FakeSupabaseInstance.targets.where((c) => c == 'get_pending_notice').length, asked + 1);
      expect(find.text('View').hitTestable(), findsNothing);
      await close(t);
    });

    Map<String, dynamic> workout({String status = 'scheduled', String? buddyStatus}) => {
          'id': 'w1',
          'user_id': buddyStatus == null ? _me : 'sam',
          'buddy_id': buddyStatus == null ? null : _me,
          'buddy_status': buddyStatus,
          'status': status,
          'workout_type': 'Upper Body',
          'workout_time': '18:00:00',
          'planned_at': DateTime(2026, 12, 29, 18).toUtc().toIso8601String(),
          'creator': {'display_name': _spaced},
        };
    int asked(String call) => FakeSupabaseInstance.targets.where((c) => c == call).length;

    testWidgets('the two boxes: in their place, and the first with nothing planned', (t) async {
      await open(t);
      expect(t.getRect(find.byType(WorkoutBox)), const Rect.fromLTWH(24, 606, 156, 56));
      expect(t.getRect(find.byType(CoachBox)), const Rect.fromLTWH(196, 606, 156, 56));
      expect(find.text('No invites today'), findsOneWidget);
      await t.tap(find.text('Plan workout'));
      await settle(t, 5);
      expect(find.byType(ScheduleWorkoutSheet), findsOneWidget);
      await close(t);
    });

    testWidgets('an invite takes the room, and Coach Max keeps his face and tag', (t) async {
      workouts = [workout(buddyStatus: 'pending')];
      await open(t);
      expect(t.getRect(find.byType(WorkoutBox)), const Rect.fromLTWH(24, 606, 240, 56));
      expect(t.getRect(find.byType(CoachBox)), const Rect.fromLTWH(280, 606, 72, 56));
      expect(find.descendant(of: find.byType(CoachBox), matching: find.byType(AiCornerBadge)),
          findsOneWidget);
      expect(t.getRect(find.descendant(of: find.byType(CoachBox), matching: find.byType(AnimatedCoachMax))),
          const Rect.fromLTWH(296, 614, 40, 40));
      expect(find.text("Today's tip"), findsNothing);
      await close(t);
    });

    for (final (label, call, done) in [
      ('Accept', 'accept_workout_invite', 'Workout invitation accepted'),
      ('Decline', 'decline_workout_invite', 'Workout invitation declined'),
    ]) {
      testWidgets('$label: asks the server once for two taps, says so, and loads again', (t) async {
        workouts = [workout(buddyStatus: 'pending')];
        final other = FakeSupabaseInstance.reply;
        FakeSupabaseInstance.reply = (req) =>
            req.url.pathSegments.last == call ? {'state': 'closed'} : other(req);
        await open(t);
        final before = asked(call);
        workouts = [];
        await t.tap(find.bySemanticsLabel(label));
        await t.tap(find.bySemanticsLabel(label));
        await settle(t);
        expect(asked(call), before + 1);
        expect(find.text(done), findsOneWidget);
        expect(find.text('No invites today'), findsOneWidget);
        await close(t);
      });
    }

    testWidgets('an invite the sender cancelled is gone', (t) async {
      workouts = [workout(status: 'cancelled', buddyStatus: 'pending')];
      await open(t);
      expect(find.text('No invites today'), findsOneWidget);
      await close(t);
    });

    testWidgets('workouts not loaded: it does not claim there are no invites', (t) async {
      failing = {'workouts'};
      await open(t);
      expect(find.text('No invites today'), findsNothing);
      expect(find.text("Couldn't load"), findsOneWidget);
      expect(find.text('Plan workout'), findsOneWidget);
      await close(t);
    });

    testWidgets('an active workout goes on with the check-in, as Continue did', (t) async {
      workouts = [workout(status: 'in_progress')];
      await open(t);
      await t.tap(find.text('In progress'));
      await t.pump();
      expect(t.widget<CheckInButton>(find.byType(CheckInButton)).busy, isTrue);
      await settle(t, 10);
      await close(t);
    });

    testWidgets('while Coach Max talks the check-in sheet waits, and Check In does not start',
        (t) async {
      await open(t);
      await t.tap(find.byType(CoachBox));
      await settle(t, 40);
      expect(find.bySemanticsLabel('Tip from Coach Max'), findsOneWidget);
      expect(find.semantics.byLabel('Close'), findsOne);
      expect(find.semantics.byLabel('Check In'), findsNothing, reason: 'a reader stays in the bubble');
      // What the auto-open, the plan dialog and the header's count ask.
      expect(ModalRoute.of(t.element(find.byType(StreakNumber)))!.isCurrent, isFalse);
      await t.tapAt(const Offset(300, 725)); // Check In, under the bubble's layer
      await settle(t, 6);
      expect(find.bySemanticsLabel('Tip from Coach Max'), findsNothing);
      expect(find.byType(WorkoutSelectionModal), findsNothing);
      expect(find.semantics.byLabel('Check In'), findsOne);
      expect(ModalRoute.of(t.element(find.byType(StreakNumber)))!.isCurrent, isTrue);
      await close(t);
    });

    // Friday 6 March 2026, after the account was made. A week that is over: Home
    // asks the phone's own clock whether a break is today's, and then hides the
    // number of breaks left.
    Future<void> friday(WidgetTester t) {
      now = DateTime.utc(2026, 3, 6, 12);
      return open(t);
    }

    testWidgets('the calendar: my own check-ins and breaks, and the rest forgotten', (t) async {
      checkInDates = {'2026-03-02', '2026-03-03'};
      breakDates = {'2026-03-04'};
      await friday(t);
      for (final label in [
        'Monday, checked in',
        'Tuesday, checked in',
        'Wednesday, break day',
        'Thursday, forgotten',
        'Friday, today, not checked in yet',
        'Saturday, coming up',
      ]) {
        expect(labelled(label), findsOneWidget, reason: label);
      }
      expect(find.text('1 break left'), findsOneWidget);
      expect(find.text('Diamond Status'), findsOneWidget);
      expect(find.text('16 days to go'), findsOneWidget);
      await goTo(t, 1); // Coach Max, 9 days
      expect(find.text('Two Weeks'), findsOneWidget);
      await goTo(t, 2);
      expect(find.text('No streak yet'), findsOneWidget);
      await close(t);
    });

    testWidgets('joined on Thursday 1 January 2026, as the account says', (t) async {
      now = DateTime.utc(2026, 1, 2, 12);
      await open(t);
      for (final day in ['Monday', 'Tuesday', 'Wednesday']) {
        expect(labelled('$day, before you joined'), findsOneWidget);
      }
      expect(labelled('Thursday, forgotten'), findsOneWidget);
      await close(t);
    });

    testWidgets('midnight while Home is open: the calendar moves to the new day', (t) async {
      now = DateTime.utc(2026, 12, 29, 23, 59);
      await open(t);
      expect(labelled('Tuesday, today, not checked in yet'), findsOneWidget);
      now = now.add(const Duration(minutes: 1));
      await t.pump(const Duration(minutes: 1));
      expect(labelled('Wednesday, today, not checked in yet'), findsOneWidget);
      expect(labelled('Tuesday, not loaded'), findsOneWidget, reason: 'asked before it ended');
      await close(t);
    });

    for (final table in ['daily_team_checkins', 'break_day_usage']) {
      testWidgets('$table not loaded: nothing is called forgotten, no number', (t) async {
        failing = {table};
        await friday(t);
        expect(find.textContaining('forgotten'), findsNothing);
        for (final day in ['Monday', 'Tuesday', 'Wednesday', 'Thursday']) {
          expect(labelled('$day, not loaded'), findsOneWidget);
        }
        expect(find.text('Take a break'), findsOneWidget);
        await close(t);
      });
    }

    testWidgets('taking a break: the shield pops in with no skeleton, and the pill goes', (t) async {
      now = DateTime.now(); // the break is dated by the phone's own clock
      await open(t);
      await t.tap(find.text('2 breaks left'));
      await settle(t, 5);
      expect(find.text('2 left until next week'), findsOneWidget);
      final count = FakeSupabaseInstance.calls
          .lastWhere((c) => c.url.pathSegments.last == 'break_day_usage')
          .url
          .queryParameters;
      expect(count['cancelled_at'], 'is.null', reason: 'a break given back does not count');
      onBreak = {_me};
      await t.tap(find.text('Yes, take a break'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 50));
        expect(find.byType(WeekCalendar), findsOneWidget, reason: 'no skeleton');
      }
      await settle(t);
      expect(find.textContaining('breaks left'), findsNothing);
      expect(find.text('On a break'), findsOneWidget);
      expect(find.byWidgetPredicate((w) => w is Semantics && (w.properties.label ?? '').endsWith('today, break day')),
          findsOneWidget);
      await close(t);
    });

    testWidgets('a refused break keeps its message, and today stays open', (t) async {
      declared = false;
      await open(t);
      await t.tap(find.text('2 breaks left'));
      await settle(t, 5);
      await t.tap(find.text('Yes, take a break'));
      await settle(t, 5);
      expect(find.textContaining('Couldn\'t take a break day'), findsOneWidget);
      await settle(t);
      expect(find.text('Check In'), findsOneWidget);
      expect(find.text('2 breaks left'), findsOneWidget);
      await close(t);
    });

    testWidgets('0 breaks left still opens the sheet, which explains it', (t) async {
      breakDates = {'2026-03-02', '2026-03-04'};
      await friday(t);
      await t.tap(find.text('0 breaks left'));
      await settle(t, 5);
      expect(find.textContaining('used all your break days'), findsOneWidget);
      await close(t);
    });

    testWidgets('gone from Home', (t) async {
      meIn = true;
      now = DateTime.utc(2026, 12, 29, 21);
      await open(t);
      for (final text in [
        'YOUR ACTIVE STREAKS',
        'swipe to pick a buddy',
        'STREAK AT RISK',
        'TEAM ACTIVITY',
        'NEXT MILESTONE',
        'THIS WEEK',
        'Take a break day',
      ]) {
        expect(find.text(text), findsNothing, reason: text);
      }
      expect(find.textContaining('Nudge'), findsNothing);
      expect(find.textContaining('keep pace'), findsNothing);
      await close(t);
    });
  });
}
