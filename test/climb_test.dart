import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:gym_buddy_app/home/buddy_wheel.dart';
import 'package:gym_buddy_app/home/checkin_ring.dart';
import 'package:gym_buddy_app/home/climb_button.dart';
import 'package:gym_buddy_app/home/climb_filter_sheet.dart';
import 'package:gym_buddy_app/home/climb_sheet.dart';
import 'package:gym_buddy_app/home/name_plate.dart';
import 'package:gym_buddy_app/home/star_list.dart';
import 'package:gym_buddy_app/home/streak_number.dart';
import 'package:gym_buddy_app/home_screen.dart';
import 'package:gym_buddy_app/services/nickname_service.dart';
import 'package:gym_buddy_app/theme/accent_theme_provider.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/app_header.dart';
import 'package:gym_buddy_app/widgets/custom_streak_selector.dart';
import 'package:gym_buddy_app/widgets/header_motion.dart';
import 'package:gym_buddy_app/widgets/live_event_toast.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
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
  late Completer<void>? starGate; // holds a star's answer back

  setUp(() {
    buddies = [];
    coachDays = 9;
    stars = {};
    savedSort = null;
    savedOrder = null;
    saveFails = false;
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
            if (b.isIn)
              {'user_id': b.id, 'checked_in_at': DateTime.now().toUtc().toIso8601String()},
          ],
        };

    FakeSupabaseInstance.reply = (req) {
      final no = http.Response('{"message":"no"}', 400, request: req);
      switch (req.url.pathSegments.last) {
        case 'get_user_streaks':
          return [for (final b in buddies) team(b), team(_b(_coach, coachDays, name: 'Coach Max'))];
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
      for (final (who, label) in [('c', 'c, 5 days'), ('Coach Max', 'Coach Max, 9 days'), ('b', 'b, 7 days')]) {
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

  group('the tapped face', () {
    final flying = find.byKey(const ValueKey('flying_face'));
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
      ('Coach Max', _coach, 'Coach Max, 9 days'),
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
          for (final label in [RegExp('W+, 1000'), RegExp('Max.*, 365'), RegExp('W+, 14'), RegExp('Max.*, 1 day'), RegExp(r'Coach Max, \d')])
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
      bool starred(String id) => t.widget<Semantics>(on(list, 'Star $id')).properties.toggled!;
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

      await tap(t, on(list, 'Star a'));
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
      expect(t.widget<Semantics>(star).properties.toggled, isFalse);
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
      final star = on(find.byType(StarList), 'Star a');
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
    expect(find.semantics.byLabel('Coach Max, 9 days, not in yet'), findsOne);
    expect(find.semantics.byLabel('Add a buddy'), findsExactly(3));
    await tap(t, find.byTooltip('Choose who climbs'));
    expect(find.semantics.byLabel('Highest Streak. Longest streak right now. a'), findsOne);
    handle.dispose();
    await close(t);
  });
}
