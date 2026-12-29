import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:gym_buddy_app/home/break_sheet.dart';
import 'package:gym_buddy_app/home/buddy_wheel.dart';
import 'package:gym_buddy_app/home/checkin_ring.dart';
import 'package:gym_buddy_app/home/climb_button.dart';
import 'package:gym_buddy_app/home/climb_filter_sheet.dart';
import 'package:gym_buddy_app/home/climb_sheet.dart';
import 'package:gym_buddy_app/home/mountain_scene.dart';
import 'package:gym_buddy_app/home/name_plate.dart';
import 'package:gym_buddy_app/home/star_list.dart';
import 'package:gym_buddy_app/home/streak_number.dart';
import 'package:gym_buddy_app/home_screen.dart';
import 'package:gym_buddy_app/services/nickname_service.dart';
import 'package:gym_buddy_app/services/tab_refresh.dart';
import 'package:gym_buddy_app/theme/accent_theme_provider.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/app_header.dart';
import 'package:gym_buddy_app/widgets/custom_streak_selector.dart';
import 'package:gym_buddy_app/widgets/header_motion.dart';
import 'package:gym_buddy_app/widgets/live_event_toast.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import 'package:timezone/data/latest.dart' as tzdata;

import 'support/fake_supabase_instance.dart';
import 'support/roboto.dart';

const _me = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const _coach = '00000000-0000-0000-0000-000000000001';

typedef _Buddy = ({String id, String name, int days, int workouts, bool isIn});

_Buddy _b(String id, int days, {String? name, int workouts = 0, bool isIn = false}) =>
    (id: id, name: name ?? id, days: days, workouts: workouts, isIn: isIn);

void main() {
  tzdata.initializeTimeZones();
  setUpAll(() async {
    await loadRoboto();
    await FakeSupabaseInstance.init(_me);
  });

  late List<_Buddy> buddies;
  late int coachDays;
  late Set<String> stars; // team ids
  late String? savedSort;
  late List<String>? savedOrder;
  late bool saveFails;
  late Set<String> mineIn; // buddies' ids whose streak I am in for today
  late Completer<void>? starGate; // holds a star's answer back

  setUp(() {
    buddies = [];
    coachDays = 9;
    stars = {};
    savedSort = null;
    savedOrder = null;
    saveFails = false;
    mineIn = {};
    starGate = null;
    FakeSupabaseInstance.calls.clear();

    Map<String, dynamic> team(_Buddy b) => {
          'team_id': 't${b.id}',
          'streak_id': 's${b.id}',
          'team_name': b.id == _coach ? 'Coach Max' : 'Team ${b.id}',
          'team_emoji': 'x',
          'current_streak': b.days,
          'best_streak': b.days,
          'total_workouts': b.workouts,
          'is_coach_max_team': b.id == _coach,
          'is_favorite': stars.contains('t${b.id}'),
          'members': [
            {'user_id': _me, 'display_name': 'Me'},
            {'user_id': b.id, 'display_name': b.name, 'is_coach_max': b.id == _coach},
          ],
          'today_check_ins': [
            if (mineIn.contains(b.id))
              {'user_id': _me, 'checked_in_at': DateTime.now().toUtc().toIso8601String()},
            if (b.isIn)
              {'user_id': b.id, 'checked_in_at': DateTime.now().toUtc().toIso8601String()},
          ],
        };

    FakeSupabaseInstance.reply = (req) {
      final no = http.Response('{"message":"no"}', 400, request: req);
      switch (req.url.pathSegments.last) {
        case 'get_user_streaks':
          return [for (final b in buddies) team(b), team(_b(_coach, coachDays, name: 'Coach Max', isIn: mineIn.contains(_coach)))];
        case 'get_my_profile':
          return {
            'preferred_streak_sort': savedSort,
            'custom_streak_order': savedOrder,
            'current_weekly_goal': 2,
            'timezone': 'Europe/Dublin',
            'xp': 335,
            'level': 5,
            'coin_balance': 45,
          };
        case 'level_definitions':
          return {'xp_required': 550, 'title': 'x'};
        case 'user_profiles' when req.method == 'PATCH':
          if (saveFails) return no;
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          savedSort = body['preferred_streak_sort'] as String;
          savedOrder = (body['custom_streak_order'] as List?)?.cast<String>() ?? savedOrder;
          return <Object>[];
        case 'user_profiles':
          return {'avatar_id': 'lion'};
        case 'buddy_stars':
          Object answer() {
            if (saveFails) return no;
            if (req.method == 'POST') {
              stars.add((jsonDecode(req.body) as Map)['team_id'] as String);
            } else {
              stars.remove(req.url.queryParameters['team_id']!.substring(3));
            }
            return <Object>[];
          }
          return starGate == null ? answer() : starGate!.future.then((_) => answer());
        default:
          return <Object>[];
      }
    };
  });

  Future<void> settle(WidgetTester t, [int tenths = 12]) async {
    // Never pumpAndSettle: Coach Max animates for as long as he is focused.
    for (var i = 0; i < tenths; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(WidgetTester t,
      {Size size = const Size(376, 835),
      double text = 1,
      bool reduce = false,
      AccentPalette palette = AccentPalette.emeraldInk}) async {
    (await SharedPreferences.getInstance()).clear();
    nicknameService.refreshCache();
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    t.view.padding = const FakeViewPadding(top: 41, bottom: 24);
    t.view.viewPadding = const FakeViewPadding(top: 41, bottom: 24);
    addTearDown(t.view.reset);
    final motion = HeaderMotion(const TestVSync());
    final avatar = ValueNotifier<String?>(null);
    await t.pumpWidget(ChangeNotifierProvider(
      create: (_) => AccentThemeProvider(),
      child: MaterialApp(
        navigatorKey: appNavigatorKey,
        theme: AppTheme.fromAccent(palette),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(text), disableAnimations: reduce),
          child: child!,
        ),
        home: AppHeaderScope(
          motion: motion,
          avatarId: avatar,
          onAvatarTap: () {},
          onCoinsTap: () {},
          child: DashboardPage(headerMotion: motion, headerAvatar: avatar),
        ),
      ),
    ));
    await settle(t, 20);
  }

  Future<void> close(WidgetTester t) async {
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
  }

  Finder labelled(Pattern label) => find.byWidgetPredicate((w) =>
      w is Semantics && w.properties.label != null && label.matchAsPrefix(w.properties.label!) != null);
  final climb = find.byType(ClimbSheet);
  Finder on(Finder sheet, Pattern label) =>
      find.descendant(of: sheet, matching: labelled(label));

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.tap(f);
    await settle(t);
  }

  Future<void> openClimb(WidgetTester t) => tap(t, find.byType(ClimbButton));

  /// Who is on the mountain, from the top.
  List<String> names(WidgetTester t) {
    final sheet = t.widget<ClimbSheet>(climb);
    return [for (final c in sheet.buddies) c.buddy.name, sheet.coachMax!.buddy.name];
  }

  Future<void> choose(WidgetTester t, String title) async {
    await tap(t, find.byTooltip('Choose who climbs'));
    await tap(t, on(find.byType(ClimbFilterSheet), title));
  }

  String plate(WidgetTester t) => t.widget<NamePlate>(find.byType(NamePlate)).name;

  group('the climb', () {
    testWidgets('my phone: 688 high, the faces where the design has them', (t) async {
      buddies = [_b('a', 33, isIn: true), _b('b', 21), _b('c', 14), _b('d', 1)];
      await open(t);
      await openClimb(t);
      expect(t.getRect(climb), const Rect.fromLTRB(0, 147, 376, 835));
      final faces = find.descendant(of: climb, matching: find.byType(CheckInRing));
      expect([for (var i = 0; i < 5; i++) t.getCenter(faces.at(i)) - const Offset(0, 147)],
          ClimbSheet.places);
      expect(t.getSize(faces.first), const Size(72, 72));
      expect(names(t), ['a', 'b', 'c', 'd', 'Coach Max']);
      expect(find.text('33 days'), findsOneWidget);
      expect(find.text('1 day'), findsOneWidget);
      expect(on(climb, 'a, 33 days, checked in'), findsOneWidget);
      expect(on(climb, 'b, 21 days, not in yet'), findsOneWidget);
      expect(find.descendant(of: climb, matching: find.byIcon(Icons.check_rounded)), findsOneWidget);
      expect(find.descendant(of: climb, matching: find.byIcon(Icons.star_rounded)), findsNothing);
      await close(t);
    });

    testWidgets('no buddies: four free places and Coach Max', (t) async {
      savedSort = 'favorites';
      await open(t);
      expect(t.widget<ClimbButton>(find.byType(ClimbButton)).faces, isEmpty);
      await openClimb(t);
      expect(names(t), ['Coach Max']);
      expect(on(climb, 'Add a buddy'), findsNWidgets(4));
      await tap(t, on(climb, 'Add a buddy').first);
      expect(climb, findsNothing); // on to Buddies, as from the wheel
      await close(t);
    });

    testWidgets('one buddy: one face in the button, three free places', (t) async {
      buddies = [_b('a', 3)];
      await open(t);
      expect(t.getSize(find.byType(ClimbButton)), const Size(48, 48));
      await openClimb(t);
      expect(names(t), ['a', 'Coach Max']);
      expect(on(climb, 'Add a buddy'), findsNWidgets(3));
      await close(t);
    });

    testWidgets('twenty buddies: the wheel\'s four, the longest streak on top, Coach Max last', (t) async {
      savedSort = 'mostWorkouts';
      coachDays = 400;
      buddies = [for (var i = 0; i < 20; i++) _b('b$i', i, workouts: 100 - i)];
      await open(t);
      await openClimb(t);
      expect(names(t), ['b3', 'b2', 'b1', 'b0', 'Coach Max']);
      final wheel = t.widget<BuddyWheel>(find.byType(BuddyWheel));
      expect([for (final b in wheel.buddies) b!.name], ['b0', 'b1', 'b2', 'b3', 'Coach Max']);
      await close(t);
    });

    testWidgets('equal streaks keep the filter\'s order', (t) async {
      savedSort = 'mostWorkouts';
      buddies = [for (var i = 0; i < 6; i++) _b('b$i', 5, workouts: i)];
      await open(t);
      await openClimb(t);
      expect(names(t), ['b5', 'b4', 'b3', 'b2', 'Coach Max']);
      await close(t);
    });

    testWidgets('a tap on a face shows that streak on Home, and a double tap closes only the climb', (t) async {
      buddies = [_b('a', 9), _b('b', 7), _b('c', 5), _b('d', 3)];
      await open(t);
      expect(plate(t), 'a');
      for (final (who, label) in [('c', 'c, 5 days'), ('Coach Max', 'Coach Max, AI coach, 9 days'), ('b', 'b, 7 days')]) {
        await openClimb(t);
        await t.tap(on(climb, label));
        await t.tap(on(climb, label), warnIfMissed: false); // before the next frame
        await settle(t);
        expect(climb, findsNothing);
        expect(find.byType(BuddyWheel), findsOneWidget);
        expect(plate(t), who);
      }
      await close(t);
    });

    testWidgets('closes with the cross, back, a tap outside and a swipe down', (t) async {
      buddies = [_b('a', 9)];
      await open(t);
      for (final (how, act) in <(String, Future<void> Function())>[
        ('cross', () => t.tap(find.byTooltip('Close'))),
        ('back', () => t.binding.handlePopRoute()),
        ('outside', () => t.tapAt(const Offset(188, 80))),
        ('swipe', () => t.fling(on(climb, 'a, 9 days'), const Offset(0, 400), 1500)),
        ('swipe on the title', () => t.fling(find.text('Your climb'), const Offset(0, 400), 1500)),
      ]) {
        await openClimb(t);
        expect(climb, findsOneWidget, reason: how);
        await act();
        await settle(t);
        expect(climb, findsNothing, reason: how);
        expect(find.byType(BuddyWheel), findsOneWidget, reason: how);
      }
      await close(t);
    });

    testWidgets('reduced motion: there at once, gone at once', (t) async {
      buddies = [_b('a', 9)];
      await open(t, reduce: true);
      await t.tap(find.byType(ClimbButton));
      await t.pump();
      await t.pump();
      expect(t.getRect(climb).top, 147);
      await t.tap(find.byTooltip('Close'));
      await t.pump();
      await t.pump();
      expect(climb, findsNothing);
      await close(t);
    });
  });

  final flying = find.byKey(const ValueKey('flying_face'));
  group('the tapped face', () {
    final wheel = find.byType(BuddyWheel);
    Finder inRing(String name) => find.descendant(
        of: wheel, matching: find.byWidgetPredicate((w) => w is WheelFace && w.buddy.name == name));
    double words(WidgetTester t) => t
        .widget<FadeTransition>(
            find.ancestor(of: find.byType(StreakNumber), matching: find.byType(FadeTransition)).first)
        .opacity
        .value;
    double ring(WidgetTester t, String id) =>
        t.widget<CheckInRing>(find.byKey(ValueKey('checkin_ring_s$id'))).reveal!.value;

    // 'a' is on Home already: it flies all the same.
    for (final (who, id, label) in [
      ('b', 'b', 'b, 7 days'),
      ('a', 'a', 'a, 9 days'),
      ('Coach Max', _coach, 'Coach Max, AI coach, 9 days'),
    ]) {
      testWidgets('$who flies from the mountain into the ring, then the ring and the words come', (t) async {
        buddies = [_b('a', 9, isIn: true), _b('b', 7, isIn: true), _b('c', 5), _b('d', 3)];
        await open(t);
        expect(plate(t), 'a');
        await openClimb(t);
        final place = on(climb, label);
        final from = t.getRect(find.descendant(of: place, matching: find.byType(CheckInRing)));
        await t.tap(place);
        await t.pump();

        expect(t.getRect(flying).center, offsetMoreOrLessEquals(from.center, epsilon: .1));
        expect(t.getSize(flying).width, closeTo(72, .1));
        // Emoji avatars are text, and outside a page text is red and underlined.
        for (final e in t.elementList(find.descendant(of: flying, matching: find.byType(WheelFace)))) {
          expect(DefaultTextStyle.of(e).style.decoration, isNot(TextDecoration.underline));
        }
        expect(find.descendant(of: place, matching: find.byType(CheckInRing)), findsNothing,
            reason: 'it left the mountain');

        // Partway: between the two, larger than there and smaller than here.
        await t.pump(const Duration(milliseconds: 100));
        final to = t.getCenter(wheel) + const Offset(0, (BuddyWheel.over - BuddyWheel.under) / 2);
        final air = t.getRect(flying);
        expect((air.center - from.center).distance, greaterThan(20));
        expect((air.center - to).distance, greaterThan(20));
        expect(air.width, inExclusiveRange(80, 170));
        expect(climb, findsOneWidget, reason: 'the sheet is still sliding down');
        expect(inRing(who), findsNothing, reason: 'its place is empty');
        expect((words(t), ring(t, id)), (0, 0));

        await t.pump(const Duration(milliseconds: 510)); // 610
        expect(flying, findsOneWidget);
        expect(climb, findsNothing);
        final last = t.getRect(flying);
        await t.pump(const Duration(milliseconds: 20)); // 630: landed
        expect(flying, findsNothing);
        final landed = t.getRect(inRing(who));
        expect(landed.center, offsetMoreOrLessEquals(last.center, epsilon: 1));
        expect(landed.width, closeTo(last.width, 1));
        expect(plate(t), who);

        await t.pump(const Duration(milliseconds: 140)); // 150 after it landed
        expect(words(t), inExclusiveRange(.2, .99));
        await t.pump(const Duration(milliseconds: 160)); // 310
        expect(words(t), 1);
        expect(ring(t, id), inExclusiveRange(.2, .9999));
        await t.pump(const Duration(milliseconds: 600)); // 910
        expect(ring(t, id), 1);
        await close(t);
      });
    }

    testWidgets('reduced motion: it is in the ring at once', (t) async {
      buddies = [_b('a', 9), _b('b', 7)];
      await open(t, reduce: true);
      await openClimb(t);
      await t.tap(on(climb, 'b, 7 days'));
      await t.pump();
      expect(flying, findsNothing);
      expect(inRing('b'), findsOneWidget);
      expect((plate(t), words(t), ring(t, 'b')), ('b', 1, 1));
      await close(t);
    });

    testWidgets('its light goes out at the tap and comes after the words; mine stays', (t) async {
      buddies = [_b('a', 9, isIn: true), _b('b', 7, isIn: true), _b('c', 5)];
      mineIn = {'b'};
      await open(t);
      SceneLights lights() => t.widget<MountainScene>(find.byType(MountainScene)).lights;
      expect(lights().buddy, isNotNull);
      await openClimb(t);
      await t.tap(on(climb, 'b, 7 days'));
      await t.pump();
      expect((lights().me != null, lights().buddy), (true, null));
      expect(lights().label, 'You are in. b is in.', reason: 'a screen reader hears how it is');
      await t.pump(const Duration(milliseconds: 910));
      expect(lights().buddy, isNull);
      await t.pump(const Duration(milliseconds: 20));
      expect(lights().buddy, isNotNull);
      await close(t);
    });

    // On the short phone Home is scrolled, and its ring is smaller.
    for (final (size, disc) in const [(Size(376, 835), 175.0), (Size(360, 560), 140.0)]) {
      testWidgets('lands exactly on the ring at ${size.width.toInt()} x ${size.height.toInt()}', (t) async {
        buddies = [_b('a', 9), _b('b', 7), _b('c', 5), _b('d', 3)];
        await open(t, size: size);
        final home = find.ancestor(of: wheel, matching: find.byType(SingleChildScrollView)).first;
        final scroll = t
            .state<ScrollableState>(find.descendant(of: home, matching: find.byType(Scrollable)).first)
            .position;
        scroll.jumpTo(scroll.maxScrollExtent);
        await t.pump();
        await openClimb(t);
        await t.tap(on(climb, 'b, 7 days'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 619));
        final last = t.getRect(flying);
        await t.pump(const Duration(milliseconds: 2));
        final landed = t.getRect(inRing('b'));
        expect(last.center, offsetMoreOrLessEquals(landed.center, epsilon: .1));
        expect(last.width, closeTo(landed.width, .1));
        expect(landed.width, disc);
        expect(landed.top, greaterThanOrEqualTo(t.getRect(home).top), reason: 'all of it in view');
        await settle(t);
        await close(t);
      });
    }

    testWidgets('back in the air: at the end at once, and the app stays open', (t) async {
      buddies = [_b('a', 9, isIn: true), _b('b', 7, isIn: true)];
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      var left = 0;
      Object? oursToHandle; // Android asks the app about back only while true
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
        if (c.method == 'SystemNavigator.pop') left++;
        if (c.method == 'SystemNavigator.setFrameworkHandlesBack') oursToHandle = c.arguments;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await open(t);
      Future<void> fly() async {
        await openClimb(t);
        await t.tap(on(climb, 'b, 7 days'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 100));
      }

      await fly();
      expect(oursToHandle, isTrue);
      await t.binding.handlePopRoute();
      await t.pump();
      expect(left, 0);
      expect(flying, findsNothing);
      expect(inRing('b'), findsOneWidget);
      expect((plate(t), words(t), ring(t, 'b')), ('b', 1, 1));
      await settle(t);
      expect(climb, findsNothing);
      expect(oursToHandle, isFalse);

      await fly();
      await settle(t, 20);
      expect(flying, findsNothing);
      expect(oursToHandle, isFalse, reason: 'landed by itself: back is the phone\'s again');
      await t.binding.handlePopRoute();
      expect(left, 1);
      await close(t);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('the app goes to the background in the air: landed when it is back', (t) async {
      buddies = [_b('a', 9, isIn: true), _b('b', 7, isIn: true)];
      void life(List<AppLifecycleState> states) =>
          states.forEach(t.binding.handleAppLifecycleStateChanged);
      life([AppLifecycleState.resumed]);
      await open(t);
      await openClimb(t);
      await t.tap(on(climb, 'b, 7 days'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      life([AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]);
      expect(t.binding.framesEnabled, isFalse, reason: 'no frames, so nothing animates');
      life([AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]);
      await t.pump(const Duration(seconds: 30));
      await t.pump();
      expect(flying, findsNothing);
      expect(climb, findsNothing);
      expect(inRing('b'), findsOneWidget);
      expect((plate(t), words(t), ring(t, 'b')), ('b', 1, 1));
      await close(t);
    });

    testWidgets('another tab in the middle of the flight ends it', (t) async {
      buddies = [_b('a', 9), _b('b', 7)];
      await open(t);
      await openClimb(t);
      await t.tap(on(climb, 'b, 7 days'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      shownTab.value = AppTab.shop;
      addTearDown(() => shownTab.value = null);
      await t.pump();
      expect(flying, findsNothing);
      expect((words(t), ring(t, 'b')), (1, 1));
      await close(t);
    });

    testWidgets('the buddy checks in in the middle of the flight', (t) async {
      buddies = [_b('a', 9), _b('b', 7), _b('c', 5)];
      await open(t);
      await openClimb(t);
      await t.tap(on(climb, 'b, 7 days'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      final now = DateTime.now();
      Supabase.instance.client.realtime.channels
          // ignore: invalid_use_of_internal_member
          .firstWhere((c) => c.topic.endsWith('dashboard_checkins'))
          .trigger('postgres_changes', {
        'event': 'INSERT',
        'schema': 'public',
        'table': 'daily_team_checkins',
        'commit_timestamp': now.toIso8601String(),
        'eventType': 'INSERT',
        'new': {
          'team_streak_id': 'sb',
          'user_id': 'b',
          'check_in_date': now.toIso8601String().substring(0, 10),
        },
        'old': <String, dynamic>{},
        'errors': null,
      });
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(flying, findsOneWidget);
      await settle(t, 25);
      expect(flying, findsNothing);
      expect(inRing('b'), findsOneWidget);
      expect((plate(t), words(t), ring(t, 'b')), ('b', 1, 1));
      expect(t.widget<CheckInRing>(find.byKey(const ValueKey('checkin_ring_sb'))).checkedIn.first, isTrue);
      expect(t.widget<MountainScene>(find.byType(MountainScene)).lights.buddy, isNotNull);
      await close(t);
    });

    testWidgets('a scrolled climb on a short phone: it leaves from where it is', (t) async {
      buddies = [_b('a', 9), _b('b', 7), _b('c', 5), _b('d', 3)];
      await open(t, size: const Size(360, 640));
      await openClimb(t);
      final place = on(climb, 'd, 3 days');
      await t.ensureVisible(place);
      await t.pump();
      final from = t.getRect(find.descendant(of: place, matching: find.byType(CheckInRing)));
      await t.tap(place);
      await t.pump();
      expect(t.getRect(flying).center, offsetMoreOrLessEquals(from.center, epsilon: .1));
      await settle(t);
      expect(inRing('d'), findsOneWidget);
      await close(t);
    });

    testWidgets('Home gone in the middle of the flight leaves nothing behind', (t) async {
      buddies = [_b('a', 9)];
      await open(t);
      await openClimb(t);
      await t.tap(on(climb, 'a, 9 days'));
      await t.pump(const Duration(milliseconds: 100));
      await close(t);
      expect(flying, findsNothing);
    });
  });

  group('the sheets move', () {
    double scale(WidgetTester t) => t
        .widget<ScaleTransition>(
            find.ancestor(of: climb, matching: find.byType(ScaleTransition)).first)
        .scale
        .value;
    final filter = find.byType(ClimbFilterSheet);
    double pop(WidgetTester t, Finder place) => t
        .widget<Opacity>(find.ancestor(of: place, matching: find.byType(Opacity)).first)
        .opacity;
    List<double> pops(WidgetTester t) => [
          for (final label in ['a, 9 days', 'b, 7 days', 'c, 5 days', 'd, 3 days', RegExp(r'Coach Max, AI coach, \d')])
            pop(t, on(climb, label)),
        ];
    setUp(() => buddies = [_b('a', 9), _b('b', 7), _b('c', 5), _b('d', 3)]);

    testWidgets('up in 380 ms, down in 340 ms: the climb, the filter and the break sheet', (t) async {
      await open(t);
      Future<void> check(Finder sheet, Future<void> Function() up, Future<void> Function() down) async {
        final moving = find.byWidgetPredicate(
            (w) => w is AbsorbPointer && w.child is SizedBox && w.absorbing);
        await up();
        await t.pump();
        await t.pump(const Duration(milliseconds: 100));
        final partway = t.getRect(sheet).top;
        await t.pump(const Duration(milliseconds: 270)); // 370
        expect(moving, findsOneWidget);
        await t.pump(const Duration(milliseconds: 20)); // 390
        expect(moving, findsNothing);
        final top = t.getRect(sheet).top;
        expect(partway, greaterThan(top + 5));
        await down();
        await t.pump();
        await t.pump(const Duration(milliseconds: 170));
        expect(t.getRect(sheet).top, inExclusiveRange(top + 20, 835));
        await t.pump(const Duration(milliseconds: 160)); // 330
        expect(sheet, findsOneWidget);
        await t.pump(const Duration(milliseconds: 20)); // 350
        await t.pump();
        expect(sheet, findsNothing);
      }

      Future<void> back() => t.binding.handlePopRoute();
      await check(climb, () => t.tap(find.byType(ClimbButton)), back);
      await check(find.byType(BreakSheet), () => t.tap(find.textContaining('breaks left')), back);
      await openClimb(t);
      await check(filter, () => t.tap(find.byTooltip('Choose who climbs')), back);
      expect(climb, findsOneWidget);
      await close(t);
    });

    testWidgets('a second tap while a sheet moves does nothing', (t) async {
      await open(t);
      Future<void> twice(Offset at, [Offset? then]) async {
        await t.tapAt(at);
        await t.pump();
        await t.pump(const Duration(milliseconds: 100));
        await t.tapAt(then ?? at);
        await settle(t);
      }

      await twice(t.getCenter(find.byType(ClimbButton)));
      expect(climb, findsOneWidget, reason: 'the climb stays open');
      await twice(t.getCenter(find.byTooltip('Choose who climbs')));
      expect(filter, findsOneWidget, reason: 'the filter stays open');
      await twice(t.getCenter(on(filter, 'Highest Streak')) - const Offset(100, 0));
      expect(filter, findsNothing);
      expect(climb, findsOneWidget, reason: 'nobody behind the filter was tapped');
      await tap(t, find.byTooltip('Close'));

      await tap(t, find.textContaining('breaks left'));
      final before = FakeSupabaseInstance.calls.length;
      // Check In lies right behind the sheet's buttons.
      await twice(t.getCenter(find.text('Cancel')), t.getCenter(find.text('Check In')));
      expect(find.byType(BreakSheet), findsNothing);
      expect(FakeSupabaseInstance.calls, hasLength(before), reason: 'no check-in started');
      await close(t);
    });

    testWidgets('the climb shrinks to 95 % behind the filter and grows back', (t) async {
      await open(t);
      await openClimb(t);
      expect(scale(t), 1);
      await t.tap(find.byTooltip('Choose who climbs'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 60));
      expect(scale(t), inExclusiveRange(.95, 1));
      await settle(t);
      expect(scale(t), .95);
      final sheet = t.getRect(climb);
      expect(sheet.width, closeTo(376 * .95, .01));
      expect(sheet.topCenter, offsetMoreOrLessEquals(const Offset(188, 147), epsilon: .01));
      await t.binding.handlePopRoute();
      await settle(t);
      expect(scale(t), 1);
      await close(t);
    });

    testWidgets('a double tap on Star a buddy stars nobody', (t) async {
      savedSort = 'favorites';
      buddies = [for (var i = 0; i < 9; i++) _b('b$i', 9 - i)];
      await open(t);
      await openClimb(t);
      for (final place in [0, 2]) {
        final at = Offset(335, t.getCenter(on(climb, 'Star a buddy').at(place)).dy);
        await t.tapAt(at);
        await t.pump();
        await t.pump(const Duration(milliseconds: 120));
        await t.tapAt(at);
        await settle(t);
        await tap(t, find.byTooltip('Back to the climb'));
      }
      expect(FakeSupabaseInstance.targets, isNot(contains('buddy_stars')));
      await close(t);
    });

    testWidgets('it does not shrink behind the star list, a whole page', (t) async {
      savedSort = 'favorites';
      await open(t);
      await openClimb(t);
      await t.tap(on(climb, 'Star a buddy').first);
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(scale(t), 1);
      await settle(t);
      await close(t);
    });

    testWidgets('the faces pop in from the top, 70 ms apart, 420 ms each', (t) async {
      await open(t);
      await t.tap(find.byType(ClimbButton));
      await t.pump();
      expect(pops(t), everyElement(0));
      await t.pump(const Duration(milliseconds: 160)); // the first since 40 ms
      expect(pops(t)[0], greaterThan(0));
      expect(pops(t).skip(1), everyElement(0));
      await t.pump(const Duration(milliseconds: 60)); // 220
      expect(pops(t)[1], inExclusiveRange(0, pops(t)[0]));
      expect(pops(t)[2], 0);
      await t.pump(const Duration(milliseconds: 170)); // 390: open, the last at 0
      await t.tap(on(climb, RegExp(r'Coach Max, AI coach, \d')), warnIfMissed: false);
      await t.pump(const Duration(milliseconds: 40)); // 430
      expect(flying, findsNothing, reason: 'not there yet, so no tap');
      expect(pops(t)[4], inExclusiveRange(0, .9));
      await t.pump(const Duration(milliseconds: 400)); // 830
      expect(pops(t), everyElement(1));
      expect(t.binding.hasScheduledFrame, isTrue); // the face on Home breathes
      await close(t);
    });

    testWidgets('they pop in again after a choice, also the same one; not after a cross', (t) async {
      await open(t);
      await openClimb(t);
      await tap(t, find.byTooltip('Choose who climbs'));
      await t.tap(find.descendant(of: filter, matching: find.byTooltip('Close')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(pops(t), everyElement(1));
      await settle(t);

      await tap(t, find.byTooltip('Choose who climbs'));
      await t.tap(on(filter, 'Highest Streak'));
      await t.pump();
      expect(pops(t), everyElement(0));
      await t.pump(const Duration(milliseconds: 335));
      expect(pops(t), everyElement(0), reason: 'the filter is still sliding away');
      await t.pump(const Duration(milliseconds: 100));
      expect(pops(t)[0], greaterThan(0));
      await settle(t);
      expect(pops(t), everyElement(1));
      await close(t);
    });

    testWidgets('after Custom they pop in once its picker is closed', (t) async {
      savedOrder = ['ta', 'tb', 'tc', 'td'];
      await open(t);
      await openClimb(t);
      await choose(t, 'Custom');
      await t.tap(find.text('Save'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(pops(t), everyElement(0));
      await settle(t);
      expect(pops(t), everyElement(1));
      await close(t);
    });

    testWidgets('back while a sheet moves ends clean', (t) async {
      await open(t);
      await t.tap(find.byType(ClimbButton));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      await t.binding.handlePopRoute(); // on its way up
      await settle(t);
      expect(climb, findsNothing);
      await openClimb(t);
      await tap(t, find.byTooltip('Choose who climbs'));
      await t.tap(on(filter, 'Most Workouts'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      await t.binding.handlePopRoute(); // the filter on its way down
      await settle(t);
      expect(climb, findsNothing);
      expect(filter, findsNothing);
      await tap(t, find.byType(ClimbButton)); // and Home takes taps again
      expect(climb, findsOneWidget);
      await close(t);
    });

    testWidgets('reduced motion: all of it at the end at once', (t) async {
      await open(t, reduce: true);
      Future<void> now(Finder f) async {
        await t.tap(f);
        await t.pump();
        await t.pump();
      }

      await now(find.byType(ClimbButton));
      expect(t.getRect(climb).top, 147);
      expect(pops(t), everyElement(1));
      await now(find.byTooltip('Choose who climbs'));
      expect(scale(t), .95);
      await now(on(filter, 'Most Workouts'));
      expect(filter, findsNothing);
      expect([scale(t), ...pops(t)], everyElement(1));
      await close(t);
    });
  });

  testWidgets('another tab and back: nothing on Home animates, then the face breathes again and '
      'nothing is left halfway', (t) async {
    buddies = [_b('a', 9, isIn: true), _b('b', 7, isIn: true)];
    mineIn = {_coach};
    (await SharedPreferences.getInstance()).clear();
    t.view.physicalSize = const Size(376, 835);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    addTearDown(() => shownTab.value = null);
    await t.pumpWidget(ChangeNotifierProvider(
      create: (_) => AccentThemeProvider(),
      child: MaterialApp(
        theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
        home: const HomeScreen(),
      ),
    ));
    await settle(t, 20);
    if (find.byType(Dialog).evaluate().isNotEmpty) {
      Navigator.of(t.element(find.byType(Dialog))).pop(); // the weekly plan
      await settle(t, 5);
    }
    final home = find.byType(DashboardPage, skipOffstage: false);
    bool ticks() => TickerMode.valuesOf(t.element(find.descendant(
        of: home, matching: find.byType(BuddyWheel, skipOffstage: false), skipOffstage: false))).enabled;
    final max = find.descendant(
        of: find.byType(BuddyWheel, skipOffstage: false),
        matching: find.byWidgetPredicate((w) => w is WheelFace && w.focused, skipOffstage: false),
        skipOffstage: false);
    // What the face in the ring looks like now.
    List<Object?> pose() => [
          for (final e in find.descendant(
              of: max, matching: find.byType(CustomPaint, skipOffstage: false), skipOffstage: false).evaluate())
            (e.widget as CustomPaint).painter,
        ];
    Future<bool> breathes() async {
      final before = pose();
      await t.pump(const Duration(milliseconds: 300));
      final after = pose();
      return before.isNotEmpty && !identical(before.first, after.first);
    }

    void go(int tab) => t.widget<GymBuddyNavBar>(find.byType(GymBuddyNavBar)).onTabSelected(tab);

    // Coach Max in the ring: he always has art that breathes. Both are in.
    await openClimb(t);
    await t.tap(on(climb, RegExp(r'Coach Max, AI coach, \d')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 750)); // landed; ring, words and light on their way
    expect(ticks(), isTrue);
    go(3);
    await settle(t, 6);
    while (t.takeException() != null) {} // the Shop on empty answers
    expect(ticks(), isFalse);
    expect(await breathes(), isFalse);

    go(2);
    await settle(t, 6);
    while (t.takeException() != null) {}
    expect(ticks(), isTrue);
    expect(await breathes(), isTrue);
    expect(plate(t), 'Coach Max');
    expect(flying, findsNothing);
    expect(t.widget<CheckInRing>(find.descendant(of: find.byType(BuddyWheel), matching: find.byType(CheckInRing))).reveal!.value, 1);
    for (final fade in t.widgetList<FadeTransition>(
        find.ancestor(of: find.byType(StreakNumber), matching: find.byType(FadeTransition)))) {
      expect(fade.opacity.value, 1);
    }
    // The light: the scene's own fade is over too.
    final glow = [
      for (final p in t.widgetList<CustomPaint>(
          find.descendant(of: find.byType(MountainScene), matching: find.byType(CustomPaint))))
        if (p.painter case PeakLightPainter(:final glow)) glow.value,
    ].single;
    expect((glow.me, glow.buddy, glow.both), (1.0, 1.0, 1.0));
    final page = t.widget<BuddyWheel>(find.byType(BuddyWheel)).controller.page!;
    expect(page, page.roundToDouble());
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 10));
    while (t.takeException() != null) {}
  });

  for (final size in const [Size(376, 835), Size(360, 640), Size(360, 800), Size(412, 915), Size(800, 1280)]) {
    for (final text in [1.0, 2.0]) {
      testWidgets('${size.width.toInt()} x ${size.height.toInt()}, text x$text: 40 letter names fit',
          (t) async {
        savedOrder = ['ta', 'tb', 'tc', 'td'];
        stars = {'ta', 'tb'};
        buddies = [
          _b('a', 1000, name: 'W' * 40, isIn: true),
          _b('b', 365, name: 'Maximilian Bartholomew Featherstonehaugh'),
          _b('c', 14, name: 'W' * 40),
          _b('d', 1, name: 'Maximilian Bartholomew Featherstonehaugh'),
        ];
        await open(t, size: size, text: text);
        expect(t.takeException(), isNull, reason: 'Home');
        expect(t.getSize(find.byType(ClimbButton)).height, greaterThanOrEqualTo(48));
        await openClimb(t);
        expect(t.takeException(), isNull, reason: 'the climb');
        // Nobody reaches into the next place, or off the sheet.
        final sheet = t.getRect(climb);
        final rows = [
          for (final label in [RegExp('W+, 1000'), RegExp('Max.*, 365'), RegExp('W+, 14'), RegExp('Max.*, 1 day'), RegExp(r'Coach Max, AI coach, \d')])
            t.getRect(on(climb, label)),
        ];
        for (final (i, row) in rows.indexed) {
          expect(row.left, greaterThanOrEqualTo(sheet.left));
          expect(row.right, lessThanOrEqualTo(sheet.right));
          if (i > 0) expect(row.top, greaterThanOrEqualTo(rows[i - 1].bottom));
        }
        await tap(t, find.byTooltip('Choose who climbs'));
        expect(t.takeException(), isNull, reason: 'the filter');
        final filter = find.byType(ClimbFilterSheet);
        await t.ensureVisible(on(filter, 'Favorites'));
        await t.pump();
        await tap(t, on(filter, 'Favorites'));
        await t.ensureVisible(on(climb, 'Star a buddy').first);
        await t.pump();
        await tap(t, on(climb, 'Star a buddy').first);
        expect(find.byType(StarList), findsOneWidget);
        expect(t.takeException(), isNull, reason: 'the star list');
        await close(t);
      });
    }
  }

  group('who climbs', () {
    testWidgets('the sheet has the four filters, each with the faces it gives', (t) async {
      savedOrder = ['td', 'te'];
      stars = {'tb', 'te'};
      buddies = [
        _b('a', 9, workouts: 1),
        _b('b', 8, workouts: 2),
        _b('c', 7, workouts: 3),
        _b('d', 6, workouts: 4),
        _b('e', 5, workouts: 5),
      ];
      await open(t);
      await openClimb(t);
      await tap(t, find.byTooltip('Choose who climbs'));
      expect(climb, findsOneWidget); // stays under it
      expect(
        [for (final c in t.widget<ClimbFilterSheet>(find.byType(ClimbFilterSheet)).choices)
          '${c.title}|${c.subtitle}|${c.selected}|${c.buddies.map((b) => b.name).join(' ')}'],
        [
          'Highest Streak|Longest streak right now|true|a b c d',
          'Most Workouts|Most workouts together|false|e d c b',
          'Favorites|Buddies you starred|false|b e',
          'Custom|Pick your own 4|false|d e a b',
        ],
      );
      for (final title in ['Highest Streak', 'Most Workouts', 'Favorites', 'Custom']) {
        expect(t.getSize(on(find.byType(ClimbFilterSheet), title)).height, greaterThanOrEqualTo(72));
      }
      // Back closes the filter, not the climb.
      await t.binding.handlePopRoute();
      await settle(t);
      expect(find.byType(ClimbFilterSheet), findsNothing);
      expect(climb, findsOneWidget);
      await close(t);
    });

    testWidgets('Custom that was never set up shows no faces', (t) async {
      buddies = [_b('a', 9)];
      await open(t);
      await openClimb(t);
      await tap(t, find.byTooltip('Choose who climbs'));
      expect(t.widget<ClimbFilterSheet>(find.byType(ClimbFilterSheet)).choices.last.buddies, isEmpty);
      await close(t);
    });

    testWidgets('a choice goes back to the climb with its people, and is saved', (t) async {
      buddies = [for (var i = 0; i < 6; i++) _b('b$i', i, workouts: 10 - i)];
      await open(t);
      await openClimb(t);
      expect(names(t), ['b5', 'b4', 'b3', 'b2', 'Coach Max']);
      await choose(t, 'Most Workouts');
      expect(find.byType(ClimbFilterSheet), findsNothing);
      expect(names(t), ['b3', 'b2', 'b1', 'b0', 'Coach Max']);
      expect(savedSort, 'mostWorkouts');
      expect(t.widget<ClimbSheet>(climb).note, isNull);
      await tap(t, find.byTooltip('Close'));
      expect(plate(t), 'b0'); // the wheel follows, from its first buddy
      await close(t);
    });

    testWidgets('a choice that is not saved says so on the climb, until one is', (t) async {
      buddies = [_b('a', 1, workouts: 1), _b('b', 2)];
      await open(t);
      await openClimb(t);
      saveFails = true;
      await choose(t, 'Most Workouts');
      const text = "Couldn't save. Showing Most Workouts for now. "
          'The app will open on Highest Streak next time.';
      expect(find.descendant(of: climb, matching: find.text(text)), findsOneWidget);
      expect(t.widget<Text>(find.text(text)).style!.color, kStreakSortFailColor);
      saveFails = false;
      await choose(t, 'Most Workouts');
      expect(find.textContaining("Couldn't"), findsNothing);
      await close(t);
    });

    testWidgets('Best All-Time, saved before, opens on Highest Streak and writes nothing', (t) async {
      savedSort = 'bestAllTime';
      buddies = [_b('a', 1), _b('b', 2)];
      await open(t);
      expect(plate(t), 'b');
      expect(savedSort, 'bestAllTime');
      await close(t);
    });

    testWidgets('Custom: its own picker with my four in it, then back on the climb', (t) async {
      savedOrder = ['ta', 'tb', 'tc', 'td'];
      buddies = [for (final (i, id) in ['a', 'b', 'c', 'd', 'e'].indexed) _b(id, i + 1)];
      await open(t);
      await openClimb(t);
      await choose(t, 'Custom');
      final picker = find.byType(CustomStreakSelector);
      expect([for (final s in t.widget<CustomStreakSelector>(picker).currentSelection!) s.teamId],
          ['ta', 'tb', 'tc', 'td']);
      await tap(t, find.text('Save'));
      expect(picker, findsNothing);
      expect(names(t), ['d', 'c', 'b', 'a', 'Coach Max']);
      expect(savedSort, 'custom');
      expect(find.descendant(of: climb, matching: find.text('Custom order saved!')), findsOneWidget);
      await tap(t, find.byTooltip('Close'));
      expect(plate(t), 'a');
      await openClimb(t); // said once
      expect(t.widget<ClimbSheet>(climb).note, isNull);
      await close(t);
    });

    testWidgets('Custom that is not saved says so; without buddies it says that', (t) async {
      buddies = [_b('a', 1)];
      await open(t);
      await openClimb(t);
      await choose(t, 'Custom');
      await tap(t, find.descendant(of: find.byType(BuddyRowButton), matching: find.byIcon(Icons.add)));
      saveFails = true;
      await tap(t, find.text('Save'));
      expect(find.descendant(of: climb, matching: find.text("Couldn't save your Custom order.")),
          findsOneWidget);
      await close(t);

      saveFails = false;
      buddies = [];
      await open(t);
      await openClimb(t);
      await choose(t, 'Custom');
      expect(find.byType(CustomStreakSelector), findsNothing);
      expect(find.text('Add some workout buddies first!'), findsOneWidget);
      await close(t);
    });
  });

  group('my stars', () {
    List<http.Request> starCalls() =>
        [for (final c in FakeSupabaseInstance.calls) if (c.url.pathSegments.last == 'buddy_stars') c];

    testWidgets('Star a buddy: the list, saved at each tap, then the climb with them', (t) async {
      savedSort = 'favorites';
      stars = {'ta'};
      buddies = [for (var i = 0; i < 6; i++) _b(['a', 'b', 'c', 'd', 'e', 'f'][i], i + 1)];
      await open(t);
      await openClimb(t);
      expect(names(t), ['a', 'Coach Max']);
      expect(on(climb, 'Star a buddy'), findsNWidgets(3));
      await tap(t, on(climb, 'Star a buddy').first);

      final list = find.byType(StarList);
      expect([for (final b in t.widget<StarList>(list).buddies) b.name], ['f', 'e', 'd', 'c', 'b', 'a']);
      bool starred(String id) => on(list, 'Unstar $id').evaluate().isNotEmpty;
      expect(starred('a'), isTrue);
      expect(starred('f'), isFalse);
      expect(t.getSize(on(list, 'Star f')), const Size(48, 48));

      await tap(t, on(list, 'Star f'));
      expect(stars, {'ta', 'tf'}); // before the list is closed
      expect(starred('f'), isTrue);
      final post = starCalls().last;
      expect(post.method, 'POST');
      expect(jsonDecode(post.body), {'team_id': 'tf', 'user_id': _me});
      expect(post.headers['Prefer'] ?? post.headers['prefer'], contains('resolution=ignore-duplicates'));

      await tap(t, on(list, 'Unstar a'));
      expect(stars, {'tf'});
      final del = starCalls().last;
      expect(del.method, 'DELETE');
      expect(del.url.queryParameters, {'team_id': 'eq.ta', 'user_id': 'eq.$_me'});

      await tap(t, find.byTooltip('Back to the climb'));
      expect(names(t), ['f', 'Coach Max']);
      expect(FakeSupabaseInstance.targets, isNot(contains('team_streaks')));
      await close(t);
    });

    testWidgets('more than four starred: the four longest', (t) async {
      savedSort = 'favorites';
      buddies = [for (var i = 0; i < 6; i++) _b('b$i', i + 1)];
      stars = {for (var i = 0; i < 6; i++) 'tb$i'};
      await open(t);
      await openClimb(t);
      expect(names(t), ['b5', 'b4', 'b3', 'b2', 'Coach Max']);
      expect(on(climb, 'Star a buddy'), findsNothing);
      await close(t);
    });

    testWidgets('a star that is not saved goes back and says so', (t) async {
      savedSort = 'favorites';
      buddies = [_b('a', 1)];
      await open(t);
      await openClimb(t);
      await tap(t, on(climb, 'Star a buddy').first);
      saveFails = true;
      final star = on(find.byType(StarList), 'Star a');
      await tap(t, star);
      expect(star, findsOneWidget); // not "Unstar a"
      expect(find.text("Couldn't save that star. Try again."), findsOneWidget);
      await tap(t, find.byTooltip('Back to the climb'));
      expect(names(t), ['Coach Max']);
      await close(t);
    });

    testWidgets('a second tap waits for the first one\'s answer', (t) async {
      savedSort = 'favorites';
      buddies = [_b('a', 1)];
      await open(t);
      await openClimb(t);
      await tap(t, on(climb, 'Star a buddy').first);
      starGate = Completer();
      final star = on(find.byType(StarList), RegExp(r'^(Star|Unstar) a$'));
      await tap(t, star);
      await tap(t, star);
      expect(starCalls(), hasLength(1));
      starGate!.complete();
      starGate = null;
      await settle(t);
      expect(stars, {'ta'});
      await tap(t, star);
      expect(stars, isEmpty);
      await close(t);
    });

    testWidgets('the star on Home\'s ring: with Favorites on, the buddy leaves once it is saved', (t) async {
      savedSort = 'favorites';
      stars = {'ta', 'tb'};
      buddies = [_b('a', 5), _b('b', 3)];
      await open(t);
      expect(plate(t), 'a');
      starGate = Completer();
      final star = find.byKey(const ValueKey('fav_star_sa'));
      await tap(t, star);
      expect(plate(t), 'a'); // not saved yet
      starGate!.complete();
      starGate = null;
      await settle(t);
      expect(stars, {'tb'});
      final wheel = t.widget<BuddyWheel>(find.byType(BuddyWheel));
      expect([for (final b in wheel.buddies) b?.name], ['b', 'Coach Max', null]);
      await close(t);
    });

    testWidgets('no stars at all: Coach Max and free places on Home', (t) async {
      savedSort = 'favorites';
      buddies = [_b('a', 5), _b('b', 3)];
      await open(t);
      final wheel = t.widget<BuddyWheel>(find.byType(BuddyWheel));
      expect([for (final b in wheel.buddies) b?.name], ['Coach Max', null, null]);
      await close(t);
    });
  });

  for (final palette in const [AccentPalette.signalBlue, AccentPalette.limeSpark]) {
    testWidgets('${palette.name}: the climb is night there too', (t) async {
      buddies = [_b('a', 9)];
      await open(t, palette: palette);
      await openClimb(t);
      expect(AppColors.of(t.element(climb)).claySurface, AppColors.fromAccent(AccentPalette.emeraldInk).claySurface);
      await tap(t, find.byTooltip('Choose who climbs'));
      await close(t);
    });
  }

  testWidgets('a screen reader gets the button, the places from the top and the choices', (t) async {
    final handle = t.ensureSemantics();
    buddies = [_b('a', 9, isIn: true)];
    await open(t);
    expect(find.semantics.byLabel('Your climb'), findsOne);
    await openClimb(t);
    expect(find.semantics.byLabel('a, 9 days, checked in'), findsOne);
    expect(find.semantics.byLabel('Coach Max, AI coach, 9 days, not in yet'), findsOne);
    expect(find.semantics.byLabel('Add a buddy'), findsExactly(3));
    await tap(t, find.byTooltip('Choose who climbs'));
    expect(find.semantics.byLabel('Highest Streak. Longest streak right now. a'), findsOne);
    handle.dispose();
    await close(t);
  });
}
