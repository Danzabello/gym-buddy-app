import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/home/buddy_wheel.dart';
import 'package:gym_buddy_app/home/check_in_button.dart';
import 'package:gym_buddy_app/home/checkin_ring.dart';
import 'package:gym_buddy_app/home/glass_card.dart';
import 'package:gym_buddy_app/home/home_skeleton.dart';
import 'package:gym_buddy_app/home/mountain_scene.dart';
import 'package:gym_buddy_app/home/name_plate.dart';
import 'package:gym_buddy_app/home/on_break_sheet.dart';
import 'package:gym_buddy_app/home/streak_number.dart';
import 'package:gym_buddy_app/home/week_calendar.dart';
import 'package:gym_buddy_app/home_screen.dart';
import 'package:gym_buddy_app/services/nickname_service.dart';
import 'package:gym_buddy_app/services/team_streak_service.dart' show creditedDays;
import 'package:gym_buddy_app/theme/accent_theme_provider.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/utils/app_dates.dart';
import 'package:gym_buddy_app/widgets/app_header.dart';
import 'package:gym_buddy_app/widgets/header_motion.dart';
import 'package:gym_buddy_app/widgets/live_event_toast.dart';
import 'package:gym_buddy_app/widgets/skeleton_box.dart';
import 'package:gym_buddy_app/widgets/workout_celebration.dart';
import 'package:gym_buddy_app/widgets/workout_checkin_sheet.dart';
import 'package:gym_buddy_app/widgets/workout_selection_modal.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import 'package:timezone/data/latest.dart' as tzdata;

import 'support/fake_supabase_instance.dart';
import 'support/roboto.dart';

const _me = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const _coach = '00000000-0000-0000-0000-000000000001';
const _skins = [AccentPalette.emeraldInk, AccentPalette.signalBlue, AccentPalette.limeSpark];

Map<String, dynamic> _team(String buddy,
        {String name = 'Sam', int streak = 14, List<String> inToday = const []}) =>
    {
      'team_id': 't$buddy',
      'streak_id': 's$buddy',
      'team_name': buddy == _coach ? 'Coach Max' : 'Team $buddy',
      'team_emoji': 'x',
      'current_streak': streak,
      'best_streak': streak,
      'is_coach_max_team': buddy == _coach,
      'members': [
        {'user_id': _me, 'display_name': 'Me'},
        {
          'user_id': buddy,
          'display_name': buddy == _coach ? 'Coach Max' : name,
          'is_coach_max': buddy == _coach,
        },
      ],
      'today_check_ins': [
        for (final id in inToday)
          {'user_id': id, 'checked_in_at': DateTime.now().toUtc().toIso8601String()},
      ],
    };

/// Home as a whole in the states that are not "loaded, at my phone's size".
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

  late DateTime now;
  late List<Map<String, dynamic>> teams;
  late List<Map<String, dynamic>> workouts;
  late bool meIn, offline;
  late Set<String> onBreak;
  late Object? notice;
  late List<Map<String, dynamic>> zones; // of the buddies; none: Dublin
  late Completer<void>? streaksGate; // holds the streaks back

  setUp(() {
    now = DateTime.now();
    teams = [_team('sam'), _team(_coach, streak: 9)];
    workouts = [];
    meIn = offline = false;
    onBreak = {};
    notice = null;
    zones = [];
    streaksGate = null;
    HeaderMotion.session = null;
    FakeSupabaseInstance.calls.clear();
    FakeSupabaseInstance.reply = (req) {
      if (offline) throw const SocketException('down');
      return switch (req.url.pathSegments.last) {
        'get_user_streaks' =>
          streaksGate == null ? teams : streaksGate!.future.then((_) => teams),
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
        'weekly_break_plans' => {'id': 'p'}, // no plan dialog over Home
        'are_on_break_today' => [
            for (final id in onBreak) {'user_id': id, 'on_break': true},
          ],
        'break_day_usage' => [
            if (onBreak.contains(_me)) {'break_date': localTodayString()},
          ],
        'daily_team_checkins' => [
            if (meIn) {'id': 'x', 'check_in_date': localTodayString()},
          ],
        'get_pending_notice' => notice,
        'get_teammate_timezones' => zones,
        _ => <Object>[],
      };
    };
  });

  final invite = {
    'id': 'w1',
    'user_id': 'sam',
    'buddy_id': _me,
    'buddy_status': 'pending',
    'status': 'scheduled',
    'workout_type': 'Legs',
    'planned_at': DateTime.now().toUtc().toIso8601String(),
    'creator': {'display_name': 'Sam'},
  };

  Future<void> settle(WidgetTester t, [int tenths = 20]) async {
    // Never pumpAndSettle: Coach Max animates for as long as he is focused.
    for (var i = 0; i < tenths; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(WidgetTester t,
      {Size size = const Size(376, 835),
      double text = 1,
      bool bold = false,
      bool reduce = false,
      bool keepSaved = false,
      AccentPalette palette = AccentPalette.emeraldInk,
      int tenths = 20}) async {
    final prefs = await SharedPreferences.getInstance();
    if (!keepSaved) await prefs.clear();
    await prefs.setString('accent_theme',
        AccentTheme.values.singleWhere((e) => AccentPalette.forTheme(e) == palette).name);
    nicknameService.refreshCache();
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    final bars = FakeViewPadding(top: size.width > size.height ? 24 : 41, bottom: 86);
    t.view.padding = bars;
    t.view.viewPadding = bars;
    addTearDown(t.view.reset);
    final motion = HeaderMotion(const TestVSync());
    final avatar = ValueNotifier<String?>(null);
    await t.pumpWidget(ChangeNotifierProvider(
      create: (_) => AccentThemeProvider(),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        navigatorKey: appNavigatorKey,
        theme: AppTheme.fromAccent(palette),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(text), boldText: bold, disableAnimations: reduce),
          child: child!,
        ),
        home: AppHeaderScope(
          motion: motion,
          avatarId: avatar,
          onAvatarTap: () {},
          onCoinsTap: () {},
          child: DashboardPage(headerMotion: motion, headerAvatar: avatar, clock: () => now),
        ),
      ),
    ));
    await settle(t, tenths);
  }

  Future<void> close(WidgetTester t) async {
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  }

  Finder labelled(Pattern label) => find.bySemanticsLabel(label);
  final skeleton = find.byType(HomeSkeleton);
  final failed = find.byType(HomeLoadFailed);
  NamePlate plate(WidgetTester t) => t.widget<NamePlate>(find.byType(NamePlate));
  CheckInButton button(WidgetTester t) => t.widget<CheckInButton>(find.byType(CheckInButton));
  SceneLights lights(WidgetTester t) =>
      t.widget<MountainScene>(find.byType(MountainScene)).lights;
  List<Rect> cards(WidgetTester t, Finder inside) => [
        for (final e in find
            .descendant(of: inside, matching: find.byType(GlassCard))
            .evaluate())
          t.getRect(find.byElementPredicate((x) => x == e)),
      ];
  void lifecycle(WidgetTester t, List<AppLifecycleState> states) =>
      states.forEach(t.binding.handleAppLifecycleStateChanged);
  const away = [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused];
  const back = [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed];

  /// The server's updates, read on a return to the app: the last ones as the
  /// pill under the header, which stays for the whole app run.
  Future<void> updates(WidgetTester t, {required bool some}) async {
    notice = !some
        ? null
        : {
            'kind': 'own',
            'items': [
              {'id': 'n1', 'kind': 'own', 'lost_streak': 3, 'buddy_name': 'Sam'},
            ],
            'others': 2,
          };
    lifecycle(t, [AppLifecycleState.resumed]);
    await open(t);
    if (find.text('Got it').evaluate().isEmpty) {
      lifecycle(t, away);
      lifecycle(t, back);
      await settle(t);
    }
    if (some) {
      await t.tap(find.text('Got it'));
      await settle(t);
    }
    expect(find.text('You have 2 more updates'), some ? findsOneWidget : findsNothing);
  }

  group('loading', () {
    for (final size in const [Size(376, 835), Size(360, 640), Size(800, 1280)]) {
      testWidgets('${size.width.toInt()} x ${size.height.toInt()}: every shape is where its part will be',
          (t) async {
        streaksGate = Completer();
        await open(t, size: size);
        expect(skeleton, findsOneWidget);
        expect(labelled('Loading your streaks'), findsOneWidget);
        expect(find.byType(AppHeader), findsOneWidget, reason: 'the real header');
        final circles = [
          for (final e in find.byType(SkeletonBox).evaluate())
            if ((e.widget as SkeletonBox).shape == BoxShape.circle)
              t.getRect(find.byWidget(e.widget)),
        ]..sort((a, b) => a.left.compareTo(b.left));
        final glass = cards(t, skeleton); // calendar, two boxes, button
        expect(glass, hasLength(4));

        streaksGate!.complete();
        await settle(t);
        expect(skeleton, findsNothing);
        expect(circles[1], rectMoreOrLessEquals(t.getRect(find.byType(CheckInRing)), epsilon: .01));
        expect(circles[0], rectMoreOrLessEquals(t.getRect(labelled('Add a buddy')), epsilon: .01));
        expect(circles[2], rectMoreOrLessEquals(t.getRect(labelled('Show Coach Max, AI coach')), epsilon: .01));
        final loaded = cards(t, find.byType(SingleChildScrollView).first);
        for (var i = 0; i < 3; i++) {
          final margin = i == 0 ? 24.0 : 0.0; // the calendar's own
          expect(glass[i],
              rectMoreOrLessEquals(EdgeInsets.symmetric(horizontal: margin).deflateRect(loaded[i]), epsilon: .01));
        }
        expect(glass[3], rectMoreOrLessEquals(t.getRect(find.byType(CheckInButton)), epsilon: .01));
        await close(t);
      });
    }

    testWidgets('reduced motion: the shapes do not shimmer', (t) async {
      streaksGate = Completer();
      await open(t, reduce: true);
      expect(skeleton, findsOneWidget);
      expect(SchedulerBinding.instance.transientCallbackCount, 0);
      streaksGate!.complete();
      await settle(t, 5);
      await close(t);
    });

    testWidgets('a reload shows it too, and the climb stays shut until it is done', (t) async {
      workouts = [invite];
      await open(t);
      streaksGate = Completer();
      await t.tap(labelled(RegExp('^Decline')));
      await settle(t, 5);
      expect(skeleton, findsOneWidget);
      await t.tap(labelled('Your climb'));
      await settle(t, 5);
      expect(find.text('Your climb'), findsNothing);
      streaksGate!.complete();
      await settle(t, 5);
      await close(t);
    });
  });

  // 3.1 is the largest system text on any phone; Android stops at 2.
  for (final size in const [
    Size(360, 640), Size(376, 835), Size(412, 1000), Size(800, 1280), //
    Size(640, 360), Size(835, 376),
  ]) {
    for (final (text, bold) in const [(1.0, true), (2.0, true), (3.1, true)]) {
      testWidgets('${size.width.toInt()} x ${size.height.toInt()}, bold text x$text: nothing overflows',
          (t) async {
        // Loading, a failed load, Coach Max only, and long words everywhere.
        streaksGate = Completer();
        await open(t, size: size, text: text, bold: bold, tenths: 5);
        expect(skeleton, findsOneWidget);
        expect(t.takeException(), isNull, reason: 'loading');
        teams = [];
        streaksGate!.complete();
        await settle(t);
        expect(failed, findsOneWidget);
        await close(t);

        streaksGate = null;
        teams = [_team(_coach, streak: 0)];
        await open(t, size: size, text: text, bold: bold);
        await close(t);

        teams = [
          _team('sam', name: 'W' * 40, streak: 1000, inToday: ['sam']),
          _team(_coach, streak: 9),
        ];
        await open(t, size: size, text: text, bold: bold);
        for (final slot in [10081, 10082]) {
          t.widget<BuddyWheel>(find.byType(BuddyWheel)).controller.jumpToPage(slot);
          await settle(t, 3);
        }
        await t.ensureVisible(find.byType(CheckInButton));
        await t.pump();
        expect(t.getRect(find.byType(CheckInButton)).bottom, lessThanOrEqualTo(size.height - 86));
        await close(t);
      });
    }
  }

  group('nothing claims what we do not know', () {
    testWidgets('first start without internet: it says so, and Try again loads', (t) async {
      offline = true;
      await open(t, tenths: 250); // it retries for a while by itself
      expect(failed, findsOneWidget);
      expect(find.text("Couldn't load your streaks"), findsOneWidget);
      expect(find.textContaining(RegExp('No active|forgotten|to go|day streak')), findsNothing);
      expect(find.text('0'), findsNothing);
      expect(find.descendant(of: find.byType(AppHeader), matching: find.text('–')), findsOneWidget);
      expect(labelled('Coins, not loaded. Opens coin history'), findsOneWidget);

      offline = false;
      streaksGate = Completer();
      await t.tap(find.text('Try again'));
      await settle(t, 3);
      expect(skeleton, findsOneWidget);
      streaksGate!.complete();
      await settle(t);
      expect(find.text('14 day streak'), findsOneWidget);
      expect(find.text('45'), findsOneWidget);
      await close(t);
    });

    testWidgets('a new user with only Coach Max: a real 0, and two places for a buddy', (t) async {
      teams = [_team(_coach, streak: 0)];
      await open(t);
      expect(find.text('0 day streak'), findsOneWidget);
      expect(plate(t).name, 'Coach Max');
      expect(find.text('First Check-in'), findsOneWidget);
      expect(labelled('Add a buddy'), findsNWidgets(2));
      await close(t);
    });

    testWidgets('without internet the saved copy shows', (t) async {
      meIn = true;
      teams = [_team('sam', inToday: [_me]), _team(_coach, streak: 9)];
      await open(t);
      await close(t);
      offline = true;
      await open(t, keepSaved: true);
      expect(failed, findsNothing);
      expect(find.text('14 day streak'), findsOneWidget);
      expect(button(t).done, isTrue);
      expect(lights(t).me, isNotNull);
      await close(t);
    });
  });

  group('a new day', () {
    /// Everybody in today, or both of us on a break.
    Future<void> openToday(WidgetTester t, {bool breaks = false}) async {
      meIn = !breaks;
      workouts = [invite];
      if (breaks) onBreak = {_me, 'sam'};
      teams = [_team('sam', inToday: breaks ? [] : [_me, 'sam']), _team(_coach, streak: 9)];
      await open(t);
      expect((button(t).done, button(t).onBreak), (!breaks, breaks));
      expect((plate(t).checkedIn, plate(t).onBreak), (!breaks, breaks));
      expect(lights(t).me != null, !breaks);
      offline = true;
      now = DateTime(now.year, now.month, now.day + 1, 0, 1);
    }

    void expectNewDay(WidgetTester t) {
      expect((button(t).done, button(t).onBreak), (false, false));
      expect((plate(t).checkedIn, plate(t).onBreak), (false, false));
      expect((lights(t).me, lights(t).buddy), (null, null));
      expect(t.widget<CheckInRing>(find.byType(CheckInRing)).checkedIn, everyElement(isFalse));
      expect(labelled(RegExp(', today, not checked in yet')), findsOneWidget);
      expect(find.text("Couldn't load"), findsOneWidget, reason: 'the plan was for yesterday');
      expect(labelled(RegExp('^Decline')), findsNothing);
      expect(find.text('14 day streak'), findsOneWidget, reason: 'the rest stays');
    }

    for (final breaks in [false, true]) {
      testWidgets('midnight without internet, ${breaks ? 'on a break' : 'checked in'}: all of Home moves on',
          (t) async {
        await openToday(t, breaks: breaks);
        await t.pump(const Duration(minutes: 1));
        await settle(t, 12);
        expectNewDay(t);
        await close(t);
      });
    }

    testWidgets('a buddy further west stays in until their own midnight', (t) async {
      zones = [
        {'user_id': 'sam', 'timezone': 'America/Los_Angeles'},
      ];
      final start = DateTime.now();
      // Noon here: early morning there, the same day.
      now = DateTime(start.year, start.month, start.day, 12);
      await openToday(t);
      await t.pump(const Duration(minutes: 1));
      expect(button(t).done, isFalse);
      expect(plate(t).checkedIn, isTrue);
      expect((lights(t).me, lights(t).buddy != null), (null, true));
      now = now.add(const Duration(hours: 9)); // past midnight there too
      await t.pump(const Duration(minutes: 1));
      await settle(t, 12);
      expectNewDay(t);
      await close(t);
    });

    testWidgets('opened again the next morning, without internet', (t) async {
      lifecycle(t, [AppLifecycleState.resumed]);
      await openToday(t);
      lifecycle(t, away);
      lifecycle(t, back);
      await settle(t, 12);
      expectNewDay(t);
      await close(t);
    });

    testWidgets('a load on the new day fills it in again', (t) async {
      await openToday(t);
      await t.pump(const Duration(minutes: 1));
      expectNewDay(t);
      offline = false;
      teams = [_team('sam', streak: 15, inToday: ['sam']), _team(_coach, streak: 9)];
      meIn = false;
      await t.tap(labelled('Star Sam')); // it loads afterwards
      await settle(t);
      expect(find.text('15 day streak'), findsOneWidget);
      expect((button(t).done, plate(t).checkedIn), (false, true));
      await close(t);
    });

    testWidgets('a minute later on the same day nothing is cleared', (t) async {
      await openToday(t);
      final later = DateTime.now().add(const Duration(minutes: 1));
      now = later.day == DateTime.now().day ? later : DateTime.now();
      await t.pump(const Duration(minutes: 1));
      expect((button(t).done, plate(t).checkedIn), (true, true));
      await close(t);
    });
  });

  group('the sky', () {
    SceneSky sky(WidgetTester t) => t.widget<MountainScene>(find.byType(MountainScene)).sky;
    DateTime at(int hour, [int minute = 0]) {
      final day = DateTime.now();
      return DateTime(day.year, day.month, day.day, hour, minute);
    }

    const turns = [
      (6, SceneSky.night, SceneSky.morning),
      (12, SceneSky.morning, SceneSky.afternoon),
      (17, SceneSky.afternoon, SceneSky.evening),
      (21, SceneSky.evening, SceneSky.night),
    ];
    for (final (hour, before, after) in turns) {
      testWidgets('$hour:00 passes while Home is open: ${after.name}, and nothing loads', (t) async {
        now = at(hour - 1, 58);
        await open(t);
        expect(sky(t), before);
        FakeSupabaseInstance.calls.clear();
        now = at(hour - 1, 59);
        await t.pump(const Duration(minutes: 1));
        expect(sky(t), before);
        now = at(hour);
        await t.pump(const Duration(minutes: 1));
        expect(sky(t), after);
        expect(FakeSupabaseInstance.targets, isEmpty);
        expect(skeleton, findsNothing);
        await close(t);
      });

      testWidgets('back in the app after $hour:00: ${after.name} at once', (t) async {
        lifecycle(t, [AppLifecycleState.resumed]);
        now = at(hour - 1, 59);
        await open(t);
        expect(sky(t), before);
        FakeSupabaseInstance.calls.clear();
        lifecycle(t, away);
        now = at(hour);
        lifecycle(t, back);
        await t.pump();
        expect(sky(t), after);
        expect(FakeSupabaseInstance.targets, isNot(contains('get_user_streaks')));
        await close(t);
      });
    }
  });

  testWidgets('with reduced motion a toast stays 3 seconds and does not move', (t) async {
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await open(t, reduce: true);
    LiveEventToast.showBreakBack();
    await t.pump();
    final words = find.text('Your break day is back');
    final at = t.getRect(words);
    for (var i = 0; i < 29; i++) {
      expect(t.getRect(words), at);
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(words, findsOneWidget);
    await t.pump(const Duration(milliseconds: 200));
    await t.pump();
    expect(words, findsNothing);
    await close(t);
  });

  testWidgets('a screen reader goes from top to bottom', (t) async {
    teams = [
      _team('sam', inToday: ['sam']),
      _team('jo', name: 'Jo', streak: 3),
      _team(_coach, streak: 9),
    ];
    await open(t);
    final read = [
      for (final n in t.semantics.simulatedAccessibilityTraversal())
        if (n.label.isNotEmpty) n.label.replaceAll('\n', ', '),
    ];
    final days = RegExp(
        r'^(Mon|Tues|Wednes|Thurs|Fri|Satur|Sun)day, (today, )?(checked in|not checked in yet|coming up|forgotten|not loaded)$');
    final at = [
      for (final part in [
        'Your climb',
        'Notifications',
        'You are not in yet. Sam is in.',
        '14 day streak',
        'Star Sam',
        'Open Sam, buddy profile',
        RegExp('^Sam, checked in today'),
        'Diamond Status, 16 days to go',
        '2 breaks left. Take a break',
        days,
        'No invites today. Plan workout',
        "Coach Max, AI. Hear today's tip",
        'Check In',
      ])
        read.indexWhere((l) => part is RegExp ? part.hasMatch(l) : l == part),
    ];
    expect(at, everyElement(isNonNegative), reason: '$read');
    expect(at, orderedEquals([...at]..sort()), reason: '$read');
    expect(read.where(days.hasMatch), hasLength(7));
    expect(read.join(' ').toLowerCase(), isNot(contains('friend')));
    // What can be tapped is 48 or more.
    for (final n in t.semantics.simulatedAccessibilityTraversal()) {
      if (!n.getSemanticsData().hasAction(ui.SemanticsAction.tap)) continue;
      expect(n.rect.size.shortestSide, greaterThanOrEqualTo(48), reason: n.label);
    }
    await close(t);
  });

  for (final width in [320.0, 345.0]) {
    testWidgets('$width wide (a large display size): the week still fits', (t) async {
      await open(t, size: Size(width, 640));
      final card = t.getRect(find.byType(WeekCalendar));
      for (final day in find.bySemanticsLabel(RegExp('^(Mon|Sun)day, ')).evaluate()) {
        final at = t.getRect(find.byElementPredicate((e) => e == day));
        expect(at.left, greaterThan(card.left + 24));
        expect(at.right, lessThan(card.right - 24));
      }
      await close(t);
    });
  }

  testWidgets('while a star is saved the rest of Home still answers', (t) async {
    await open(t);
    streaksGate = Completer(); // the reload after the star hangs
    await t.tap(labelled('Star Sam'));
    await settle(t, 3);
    await t.tap(labelled('Your climb'));
    await settle(t, 10);
    expect(find.text('Your climb'), findsOneWidget);
    streaksGate!.complete();
    await settle(t);
    await close(t);
  });

  testWidgets('Take a break without internet says why nothing opens', (t) async {
    await open(t);
    offline = true;
    await t.tap(labelled('2 breaks left. Take a break'));
    final toast = find.textContaining("Couldn't load. Check your internet", findRichText: true);
    var tenths = 0; // the reads retry by themselves first
    while (toast.evaluate().isEmpty && tenths++ < 200) {
      await settle(t, 1);
    }
    expect(find.text("Couldn't load. Check your internet and try again."), findsOneWidget);
    offline = false;
    await settle(t, 50);
    await close(t);
  });

  testWidgets('the star says what a tap does', (t) async {
    teams = [_team('sam')..['is_favorite'] = true, _team(_coach, streak: 9)];
    await open(t);
    expect(labelled('Unstar Sam'), findsOneWidget);
    expect(labelled('Star Sam'), findsNothing);
    await close(t);
  });

  testWidgets('a free place is dark glass at the side and see-through in the middle', (t) async {
    await open(t);
    double fill() => t
        .widgetList<Container>(find.descendant(
            of: labelled('Add a buddy'), matching: find.byType(Container)))
        .map((c) => (c.decoration! as BoxDecoration).color!.a)
        .first;
    expect(fill(), greaterThan(.7));
    t.widget<BuddyWheel>(find.byType(BuddyWheel)).controller.jumpToPage(10082);
    await settle(t, 5);
    expect(fill(), 0);
    await close(t);
  });

  /// The worst contrast of each text on the page, only under its own letters.
  /// Icons are named by their code.
  Future<Map<String, double>> contrasts(WidgetTester t) async {
    final screen = t.view.physicalSize;
    final top = t.getRect(find.byType(AppHeader)).bottom;
    final texts = <({RenderParagraph on, InlineSpan was, String text, Color color, List<Rect> at, double from})>[];
    for (final e in find.byType(RichText).evaluate()) {
      final p = e.renderObject! as RenderParagraph;
      final inHeader = e.findAncestorWidgetOfExactType<AppHeader>() != null;
      var start = 0;
      p.text.visitChildren((span) {
        final text = span is TextSpan ? span.text ?? '' : '';
        if (text.isEmpty) return true;
        final code = text.runes.first;
        if (code >= 0x1F000 && code < 0xF0000) return true; // an avatar's emoji is a picture
        final boxes = p.getBoxesForSelection(
            TextSelection(baseOffset: start, extentOffset: start += text.length));
        texts.add((
          on: p,
          was: p.text,
          text: text.runes.first >= 0xE000 ? 'icon ${text.runes.first.toRadixString(16)}' : text,
          color: span.style?.color ?? p.text.style!.color!,
          at: [for (final b in boxes) MatrixUtils.transformRect(p.getTransformTo(null), b.toRect())],
          from: inHeader ? 0 : top,
        ));
        return true;
      });
    }
    Future<Color Function(int, int)> shot() async {
      final layer = t.binding.renderViews.first.debugLayer! as OffsetLayer;
      final bytes = (await t.runAsync(
          () async => (await layer.toImage(Offset.zero & screen)).toByteData()))!;
      return (x, y) {
        final i = (y * screen.width.toInt() + x) * 4;
        return Color.fromARGB(255, bytes.getUint8(i), bytes.getUint8(i + 1), bytes.getUint8(i + 2));
      };
    }

    // The same page without the letters; their shadows stay.
    InlineSpan clear(InlineSpan s) => s is TextSpan
        ? TextSpan(
            text: s.text,
            children: s.children?.map(clear).toList(),
            style: (s.style ?? const TextStyle()).copyWith(color: const Color(0x00000000)))
        : s;
    final full = await shot();
    for (final p in {for (final x in texts) x.on}) {
      p.text = clear(p.text);
    }
    await t.pump();
    final bare = await shot();
    for (final x in texts) {
      x.on.text = x.was;
    }
    await t.pump();

    final worst = <String, double>{};
    for (final x in texts) {
      for (final box in x.at) {
        final seen = box.intersect(Rect.fromLTRB(0, x.from, screen.width, screen.height - 86));
        for (var py = seen.top.ceil(); py < seen.bottom; py++) {
          for (var px = seen.left.ceil(); px < seen.right; px++) {
            final a = full(px, py), b = bare(px, py);
            if ((a.r - b.r).abs() + (a.g - b.g).abs() + (a.b - b.b).abs() < .12) continue;
            final ratio = AppColors.contrastRatio(Color.alphaBlend(x.color, b), b);
            if (ratio < (worst[x.text] ?? 99)) worst[x.text] = ratio;
          }
        }
      }
    }
    return worst;
  }

  group('around a break', () {
    late int? ranFor; // minutes the session has been running (goal 60); null: none
    late bool credited, downAfter; // down from the credit on
    late String? creditDay; // null: today
    late Completer<void>? breakGate; // holds a load back after it has read my day

    setUp(() {
      ranFor = null;
      credited = downAfter = false;
      creditDay = breakGate = null;
      onBreak = {_me};
      LiveEventToast.dashboardTabActive = true; // or no sheet opens by itself
      final base = FakeSupabaseInstance.reply;
      FakeSupabaseInstance.reply = (req) {
        final name = req.url.pathSegments.last;
        if (credited && downAfter) throw const SocketException('down');
        if (name == 'active_checkin_sessions') {
          if (req.method == 'DELETE') ranFor = null;
          return [
            if (ranFor != null)
              {
                'id': 's1',
                'user_id': _me,
                'workout_type': 'Legs',
                'workout_emoji': 'x',
                'planned_duration': 60,
                'started_at': DateTime.now()
                    .toUtc()
                    .subtract(Duration(minutes: ranFor!))
                    .toIso8601String(),
              },
          ];
        }
        if (name == 'finish_checkin_session') {
          final wasOnBreak = onBreak.contains(_me);
          credited = true;
          ranFor = null;
          meIn = creditDay == null;
          onBreak = {};
          return {
            'credit_date': creditDay ?? localTodayString(),
            'checked_in': 2,
            'break_cancelled': wasOnBreak,
            'did_level_up': false,
            'new_level': 5,
            'partner_checked_in': 0,
            'teams': [
              for (final t in teams)
                {
                  'streak_id': t['streak_id'],
                  'team_id': t['team_id'],
                  'updated': true,
                  'new_streak': 15,
                  'old_best_streak': 14,
                  'new_best_streak': 15,
                },
            ],
          };
        }
        if (name == 'are_on_break_today' && breakGate != null) {
          return breakGate!.future.then((_) => <Object>[]);
        }
        return base(req);
      };
    });

    tearDown(() => LiveEventToast.dashboardTabActive = false);

    final sheet = find.byType(OnBreakSheet);
    final timer = find.byType(WorkoutCheckInSheet);
    final picker = find.byType(WorkoutSelectionModal);
    final toast = find.text('Your break day is back');
    WeekCalendar calendar(WidgetTester t) => t.widget<WeekCalendar>(find.byType(WeekCalendar));
    DayState today(WidgetTester t) =>
        dayState(localTodayString(), today: localTodayString(), days: calendar(t).days);

    void expectBreak(WidgetTester t, {String? reason}) {
      expect(find.text('On a break'), findsOneWidget, reason: reason);
      expect(today(t), DayState.onBreak, reason: reason);
      expect(calendar(t).breaksLeft, 1, reason: reason);
    }

    void expectIn(WidgetTester t, {String? reason}) {
      expect(find.text('Checked In'), findsOneWidget, reason: reason);
      expect(find.text('On a break'), findsNothing, reason: reason);
      expect(today(t), DayState.checkedIn, reason: reason);
      expect(calendar(t).breaksLeft, 2, reason: reason);
    }

    /// The timer sheet is open past its goal; Finish, until the server answers.
    Future<void> finish(WidgetTester t) async {
      expect(timer, findsOneWidget);
      await t.tap(find.text('Finish workout'));
      await settle(t, 4);
      expect(credited, isTrue);
    }

    /// On a weak connection every read after the credit is tried again.
    Future<void> celebration(WidgetTester t) async {
      for (var i = 0; i < 60 && !WorkoutCelebration.isShowing; i++) {
        await settle(t, 10);
      }
      expect(WorkoutCelebration.isShowing, isTrue);
    }

    testWidgets('a check-in ends it at once, and the toast comes once, after the celebration', (t) async {
      ranFor = 70;
      await open(t); // past its goal: the sheet opens by itself
      expect(today(t), DayState.onBreak);
      await finish(t);
      expectIn(t);
      await celebration(t);
      await settle(t);
      expect(toast, findsNothing, reason: 'the celebration is still up');
      WorkoutCelebration.hide();
      await settle(t, 6);
      expect(find.text('You checked in', findRichText: true), findsOneWidget);
      expect(toast, findsOneWidget);
      await settle(t, 40);
      expect(toast, findsNothing);
      expectIn(t);
      await close(t);
      await open(t, keepSaved: true); // a restart
      await settle(t, 40);
      expect(toast, findsNothing);
      expectIn(t);
      await close(t);
    });

    testWidgets('no toast after a normal check-in', (t) async {
      onBreak = {};
      ranFor = 70;
      await open(t);
      await finish(t);
      await celebration(t);
      WorkoutCelebration.hide();
      for (var i = 0; i < 20; i++) {
        await settle(t, 2);
        expect(find.byType(LiveEventToastCard), findsNothing);
      }
      expectIn(t);
      await close(t);
    });

    testWidgets('no connection right after the credit: in at once, celebrated, also after a restart', (t) async {
      ranFor = 70;
      downAfter = true;
      await open(t);
      await finish(t);
      expectIn(t, reason: 'nothing after the credit has answered');
      await celebration(t);
      WorkoutCelebration.hide();
      await settle(t, 6);
      expect(toast, findsOneWidget);
      await settle(t, 300); // the reload has given up
      expectIn(t, reason: 'the reload failed');
      await close(t);
      await open(t, keepSaved: true);
      expectIn(t, reason: 'the saved copy');
      await settle(t, 300);
      expectIn(t);
      await close(t);
    });

    testWidgets('a load that began on the break and lands after the check-in does not bring it back', (t) async {
      await open(t);
      await close(t);
      ranFor = 70;
      breakGate = Completer();
      await open(t, keepSaved: true); // painted from the saved copy, still on the break
      expectBreak(t);
      final old = breakGate!;
      downAfter = true;
      await t.tap(find.byType(CheckInButton)); // the running workout, no question
      await settle(t, 10);
      await finish(t);
      await settle(t, 300);
      expectIn(t);
      old.complete();
      await settle(t, 100);
      expectIn(t, reason: 'the old load has landed');
      WorkoutCelebration.hide();
      await close(t);
      await open(t, keepSaved: true);
      expectIn(t, reason: 'and what it saved');
      await close(t);
    });

    testWidgets('credited elsewhere, under a page: over at once, without a load', (t) async {
      await open(t);
      final nav = appNavigatorKey.currentState!;
      unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => const SizedBox())));
      await settle(t, 10);
      FakeSupabaseInstance.calls.clear();
      creditedDays.add(localTodayString());
      nav.pop();
      await settle(t, 10);
      expectIn(t);
      expect(FakeSupabaseInstance.targets, isNot(contains('get_user_streaks')));
      expect(toast, findsNothing);
      await close(t);
    });

    testWidgets('a running workout opens at once, and cancelling it leaves the break', (t) async {
      ranFor = 20;
      await open(t);
      await t.tap(find.byType(CheckInButton));
      await settle(t, 10);
      expect(timer, findsOneWidget);
      expect(sheet, findsNothing);
      ranFor = null; // as the sheet's own cancel: the row goes, then it closes
      Navigator.of(t.element(timer)).pop(false);
      await settle(t, 30);
      expectBreak(t);
      expect(FakeSupabaseInstance.targets, isNot(contains('finish_checkin_session')));
      expect(
          FakeSupabaseInstance.calls
              .where((c) => c.url.path.contains('break_day') && c.method != 'GET'),
          isEmpty,
          reason: 'the app never ends the break itself');
      await close(t);
    });

    testWidgets('the sheet: one, however often it is tapped, and both buttons', (t) async {
      await open(t);
      final button = t.getCenter(find.byType(CheckInButton));
      await t.tapAt(button);
      await t.tapAt(button);
      await settle(t, 10);
      expect(sheet, findsOneWidget);
      for (final words in [
        'On a break today',
        'Your streak is safe',
        'Feel like training after all? Check in and you get the break day back.',
      ]) {
        expect(find.text(words), findsOneWidget);
      }
      final checkIn = find.descendant(of: sheet, matching: find.byType(FilledButton));
      expect(t.getSize(checkIn), const Size(328, 56));
      final stay = find.descendant(of: sheet, matching: find.byType(TextButton));
      expect(t.getSize(stay).height, 48);

      await t.tap(stay);
      await settle(t, 10);
      expect(sheet, findsNothing);
      expect(picker, findsNothing);
      expectBreak(t);

      await t.tapAt(button);
      await settle(t, 10);
      final at = t.getCenter(checkIn);
      await t.tapAt(at);
      await t.tapAt(at);
      await settle(t, 15);
      expect(sheet, findsNothing);
      expect(picker, findsOneWidget);
      Navigator.of(t.element(picker)).pop();
      await settle(t, 10);
      expect(picker, findsNothing);
      expectBreak(t, reason: 'nothing was checked in');
      await close(t);
    });

    for (final (size, text) in const [(Size(360, 640), 1.0), (Size(360, 640), 2.0), (Size(835, 376), 2.0)]) {
      testWidgets('the sheet fits on $size at text $text, and with reduced motion is just there', (t) async {
        await open(t, size: size, text: text, reduce: true);
        await t.ensureVisible(find.byType(CheckInButton));
        await t.pump();
        await t.tap(find.byType(CheckInButton));
        await t.pump();
        await t.pump();
        await t.pump();
        final box = t.getRect(sheet);
        expect(box.bottom, size.height);
        await settle(t, 3);
        expect(t.getRect(sheet), box, reason: 'nothing moves');
        await t.ensureVisible(find.text('Stay on break'));
        await t.pump();
        await t.tap(find.text('Stay on break'));
        await settle(t, 3);
        expect(sheet, findsNothing);
        await close(t);
      });
    }

    for (final palette in _skins) {
      testWidgets('${palette.name}: the sheet can be read', (t) async {
        await open(t, palette: palette);
        await t.tap(find.byType(CheckInButton));
        await settle(t, 10);
        final seen = await contrasts(t);
        for (final words in [
          'On a break today',
          'Your streak is safe',
          'Feel like training after all? Check in and you get the break day back.',
          'Check In',
          'Stay on break',
        ]) {
          expect(seen[words], greaterThanOrEqualTo(4.5), reason: words);
        }
        await close(t);
      });
    }

    testWidgets('a finish after midnight gives yesterday its flame and leaves today open', (t) async {
      final day = DateTime.now();
      final yesterday = localDateString(DateTime(day.year, day.month, day.day - 1, 12));
      final base = FakeSupabaseInstance.reply;
      FakeSupabaseInstance.reply = (req) =>
          req.url.pathSegments.last == 'break_day_usage' && !credited
              ? [{'break_date': yesterday}]
              : base(req);
      creditDay = yesterday;
      downAfter = true;
      ranFor = 70;
      await open(t);
      DayState then() => dayState(yesterday, today: localTodayString(), days: calendar(t).days);
      expect(then(), DayState.onBreak);
      await finish(t);
      expect(then(), DayState.checkedIn);
      expect(calendar(t).days.breaks, isEmpty);
      expect(find.text('Check In'), findsOneWidget);
      expect(today(t), DayState.today);
      await celebration(t);
      WorkoutCelebration.hide();
      await settle(t, 6);
      expect(toast, findsOneWidget);
      await close(t);
    });

    testWidgets('midnight during a break: Check In again, without the sheet', (t) async {
      final day = DateTime.now();
      now = DateTime(day.year, day.month, day.day, 23, 59);
      await open(t);
      expectBreak(t);
      onBreak = {}; // the server has none for the new day
      now = DateTime(day.year, day.month, day.day + 1, 0, 0, 30);
      await t.pump(const Duration(minutes: 1));
      await settle(t, 5);
      expect(find.text('Check In'), findsOneWidget);
      await t.tap(find.byType(CheckInButton));
      await settle(t, 10);
      expect(sheet, findsNothing);
      expect(picker, findsOneWidget);
      await close(t);
    });
  });

  for (final palette in _skins) {
    for (final (hour, sky) in const [(9, 'morning'), (14, 'afternoon'), (18, 'evening'), (22, 'night')]) {
      testWidgets('${palette.name}, $sky: all text can be read, in every light', (t) async {
        final day = DateTime.now();
        now = DateTime(day.year, day.month, day.day, hour);
        for (final pill in [false, true]) {
          await updates(t, some: pill);
          await close(t);
          for (final size in const [Size(376, 835), Size(360, 640)]) {
            for (final (i, who) in const [<String>[], [_me], ['buddy'], [_me, 'buddy']].indexed) {
              for (final coachOnly in [false, true]) {
                List<String> inToday(String buddy) => [for (final id in who) id == 'buddy' ? buddy : id];
                meIn = who.contains(_me);
                onBreak = {if (i == 2) _me};
                teams = [
                  if (!coachOnly) _team('sam', inToday: inToday('sam')),
                  _team(_coach, streak: 9, inToday: inToday(_coach)),
                ];
                workouts = [
                  if (coachOnly) invite,
                ];
                await open(t, size: size, palette: palette, tenths: 25);
                Future<void> check(String where) async {
                  final all = await contrasts(t);
                  expect(all.length, greaterThan(6));
                  all.forEach((text, ratio) => expect(ratio, greaterThan(text.startsWith('icon') ? 3 : 4.5),
                      reason: '"$text", $size, $who, pill $pill, $where'));
                }

                await check('coach only $coachOnly');
                if (coachOnly) {
                  t.widget<BuddyWheel>(find.byType(BuddyWheel)).controller.jumpToPage(10081);
                  await settle(t, 14);
                  await check('Add a buddy');
                }
                final page = t
                    .stateList<ScrollableState>(find.byType(Scrollable))
                    .firstWhere((s) => s.position.axis == Axis.vertical)
                    .position;
                if (page.maxScrollExtent > 0) {
                  page.jumpTo(page.maxScrollExtent);
                  await t.pump();
                  await check('scrolled');
                }
                await close(t);
              }
            }
          }
        }
        await updates(t, some: false);
        await close(t);
        teams = [];
        await open(t, palette: palette);
        (await contrasts(t)).forEach((text, ratio) => expect(ratio, greaterThan(4.5), reason: text));
        await close(t);
      }, timeout: const Timeout(Duration(minutes: 3)));
    }

    testWidgets('${palette.name}: the update card, the live banner and the celebration lie on top', (t) async {
      LiveEventToast.dashboardTabActive = true;
      addTearDown(() => LiveEventToast.dashboardTabActive = false);
      await updates(t, some: true);
      await close(t);
      await open(t, palette: palette);
      expect(find.text('You have 2 more updates').hitTestable(), findsOneWidget);
      expect(t.getRect(find.byType(StreakNumber)).top,
          greaterThanOrEqualTo(t.getRect(find.text('You have 2 more updates')).bottom));
      expect((await contrasts(t))['You have 2 more updates'], greaterThan(4.5));

      final day = DateTime.now();
      // ignore: invalid_use_of_internal_member
      Supabase.instance.client.getChannels().lastWhere((c) => c.topic.endsWith('dashboard_checkins')).trigger('postgres_changes', {
        'event': 'INSERT',
        'eventType': 'INSERT',
        'schema': 'public',
        'table': 'daily_team_checkins',
        'commit_timestamp': day.toIso8601String(),
        'errors': null,
        'old': <String, dynamic>{},
        'new': {'team_streak_id': 'ssam', 'user_id': 'sam', 'check_in_date': localDateString(day)},
      });
      await settle(t, 10);
      final banner = find.textContaining('just checked in', findRichText: true);
      expect(banner.hitTestable(), findsOneWidget);
      expect(t.getRect(banner).top, greaterThan(41));
      expect(plate(t).checkedIn, isTrue);
      await settle(t, 40);
      expect(banner, findsNothing);

      WorkoutCelebration.show(t.element(find.byType(CheckInButton)), workoutType: 'Legs', duration: 45);
      await settle(t, 20);
      expect(find.text('Continue').hitTestable(), findsOneWidget);
      expect(find.byType(CheckInButton).hitTestable(), findsNothing);
      await t.tap(find.text('Continue'));
      await settle(t, 10);
      expect(find.byType(CheckInButton).hitTestable(), findsOneWidget);
      expect(find.byType(WeekCalendar).hitTestable(), findsOneWidget);
      await close(t);
      await updates(t, some: false);
      await close(t);
    });
  }
}
