import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:gym_buddy_app/home/buddies_layout.dart';
import 'package:gym_buddy_app/home/buddy_scene.dart';
import 'package:gym_buddy_app/home/buddy_scene_logic.dart';
import 'package:gym_buddy_app/home/dashboard_clock.dart' show Clock;
import 'package:gym_buddy_app/home/mountain_scene.dart';
import 'package:gym_buddy_app/home/scene_colors.dart';
import 'package:gym_buddy_app/services/level_service.dart';
import 'package:gym_buddy_app/theme/accent_theme_provider.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/app_header.dart';
import 'package:gym_buddy_app/widgets/friends_page_modern.dart';
import 'package:gym_buddy_app/widgets/header_motion.dart';
import 'package:gym_buddy_app/widgets/zero_buddies_view.dart';

import 'support/fake_supabase_instance.dart';
import 'support/roboto.dart';

const _me = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const _coach = '00000000-0000-0000-0000-000000000001';
const _violet = Color(0xFFA78BFA);
const _long = 'Maximiliana Montgomery-Featherstonehaugh'; // 40 letters
final _night = DateTime(2026, 12, 29, 22);

/// The layers' painters, from the back.
List<CustomPainter> _painters(WidgetTester t) => [
      for (final p in t.widgetList<CustomPaint>(
          find.descendant(of: find.byType(BuddyScene), matching: find.byType(CustomPaint))))
        p.painter!,
    ];
TentsPainter _tents(WidgetTester t) => _painters(t).whereType<TentsPainter>().single;

/// The icon font, from the Flutter SDK, so that a painted icon has its shape.
Future<void> loadMaterialIcons() async {
  final file = File('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
  await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())))).load();
}

void _size(WidgetTester t, Size size) {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

void main() {
  test('the long name has 40 letters', () => expect(_long.length, 40));

  test('tents stand on the screen, and their names never touch', () {
    for (final (stage, n) in [
      for (var n = 1; n <= 5; n++) (BuddyStage.few, n),
      (BuddyStage.none, 2),
      (BuddyStage.camp, 5),
    ]) {
      final half = (n < 5 ? 96 : 80) / 2;
      final slots = tentSlots(stage, n).take(n).toList();
      expect(slots, hasLength(n));
      for (final (i, (x, y, scale)) in slots.indexed) {
        expect(x - half, greaterThanOrEqualTo(0), reason: '$stage $n');
        expect(x + half, lessThanOrEqualTo(412), reason: '$stage $n');
        expect(x - 50 * scale, greaterThanOrEqualTo(0), reason: 'the guy lines');
        expect(y, lessThanOrEqualTo(452));
        if (i > 0) expect(x - slots[i - 1].$1, greaterThanOrEqualTo(2 * half), reason: '$stage $n');
      }
    }
    expect(tentSlots(BuddyStage.camp, 15), hasLength(15));
    expect(tentSlots(BuddyStage.few, 0), isEmpty);
  });

  group('the scene', () {
    Future<void> pump(WidgetTester t, List<SceneTent> tents,
        {BuddyStage? stage, bool still = false, Clock? clock}) async {
      _size(t, const Size(412, 915));
      await t.pumpWidget(MediaQuery(
        data: MediaQueryData(size: const Size(412, 915), disableAnimations: still),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: RepaintBoundary(
            key: const ValueKey('shot'),
            child: BuddyScene(
                stage: stage ?? BuddyStage.of(tents.length), tents: tents, clock: clock ?? () => _night),
          ),
        ),
      ));
    }

    Future<Color Function(int, int)> pixels(WidgetTester t) async {
      final box = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
      final bytes = (await t.runAsync(() async =>
          (await (await box.toImage()).toByteData(format: ui.ImageByteFormat.rawRgba))!))!;
      return (x, y) {
        final i = (y * 412 + x) * 4;
        return Color.fromARGB(255, bytes.getUint8(i), bytes.getUint8(i + 1), bytes.getUint8(i + 2));
      };
    }

    SceneTent tent(String name, [Color? lit, bool onBreak = false]) => (name: name, lit: lit, onBreak: onBreak);

    testWidgets('a tent in its ring colour is in, a dark one is not', (t) async {
      await pump(t, [tent('Sam', _violet), tent('Alex')]);
      final px = await pixels(t);
      // Left of the door: 20 out and 10 up from (158,452) and (254,444).
      expect(px(138, 442), isSameColorAs(_violet, threshold: .02));
      expect(px(234, 434), isSameColorAs(SceneColors.tentDark, threshold: .02));
      // The doors, and the light on the ground round the lit one.
      expect(px(155, 446), isSameColorAs(SceneColors.tentDoorLit, threshold: .02));
      expect(px(251, 438), isSameColorAs(SceneColors.tentDoorDark, threshold: .02));
      expect(px(110, 425).b, greaterThan(px(302, 417).b + .05));
    });

    testWidgets('camp: five named in front, small ones behind, all lit by their owner', (t) async {
      await pump(t, [for (var i = 0; i < 15; i++) tent('B$i', i == 0 || i == 5 ? _violet : null)]);
      final px = await pixels(t);
      expect(px(42 - 14, 445), isSameColorAs(_violet, threshold: .02)); // front slot 1
      expect(px(124 - 14, 445), isSameColorAs(SceneColors.tentDark, threshold: .02));
      expect(px(34 - 7, 360), isSameColorAs(_violet, threshold: .02)); // back slot 1
      expect(px(103 - 7, 357), isSameColorAs(SceneColors.tentDark, threshold: .02));
    });

    testWidgets('on a break: the shield beside the name, on a dark tent', (t) async {
      await loadMaterialIcons();
      final green = AccentPalette.emeraldInk.avatarRing; // the row's shield
      int greens(Color Function(int, int) px) => [
            for (var x = 110; x < 302; x++)
              for (var y = 455; y < 480; y++)
                if (px(x, y).g > .6 && px(x, y).r < .5) x,
          ].length;
      await pump(t, [tent('Sam'), tent('Alex')]);
      final plain = _tents(t);
      expect(greens(await pixels(t)), 0);
      final sam = plain.nameText(0, 1);

      await pump(t, [tent('Sam', null, true), tent('Alex')]);
      expect(_tents(t).shouldRepaint(plain), isTrue);
      expect(_tents(t).lightOf(0).on, 0);
      expect(t.binding.hasScheduledFrame, isFalse, reason: 'nothing to fade');
      final px = await pixels(t);
      expect(greens(px), greaterThan(40));
      expect(px(138, 442), isSameColorAs(SceneColors.tentDark, threshold: .02));
      // Name, 4, shield 12, together centred under the tent at 158.
      final left = (158 + (sam.width + 16) / 2 - 12).round();
      expect(px(left + 6, 462 + sam.height ~/ 2), isSameColorAs(green, threshold: .1));
      sam.dispose();
    });

    testWidgets('a long name gives way to the shield', (t) async {
      for (final n in [1, 5]) {
        await pump(t, [for (var i = 0; i < n; i++) tent(_long, null, true)]);
        final name = _tents(t).nameText(0, 1);
        expect(name.didExceedMaxLines, isTrue);
        expect(name.width + 16, lessThanOrEqualTo(n < 5 ? 96 : 80));
        name.dispose();
      }
    });

    testWidgets('no buddies: my tent lit, and only an outline beside it', (t) async {
      await pump(t, [tent('', _violet)], stage: BuddyStage.none);
      final px = await pixels(t);
      expect(px(138, 442), isSameColorAs(_violet, threshold: .02));
      expect(px(234, 434), isNot(isSameColorAs(SceneColors.tentDark, threshold: .02)));
      expect(t.takeException(), isNull);
    });

    testWidgets('a check-in fades in over 0.9 s, and only the tents repaint', (t) async {
      await pump(t, [tent('Sam'), tent('Alex')]);
      expect(_tents(t).lightOf(0).on, 0);
      final before = [
        for (final e in find.descendant(of: find.byType(BuddyScene), matching: find.byType(CustomPaint)).evaluate())
          e.renderObject! as RenderCustomPaint,
      ];
      expect(before, hasLength(4));
      expect([for (final b in before) b.parent is RenderRepaintBoundary], everyElement(isTrue));
      final old = _painters(t);
      await pump(t, [tent('Sam', _violet), tent('Alex')]);
      final now = _painters(t);
      expect([for (var i = 0; i < 4; i++) now[i].shouldRepaint(old[i])], [false, false, false, true]);
      await t.pump(const Duration(milliseconds: 100));
      final half = _tents(t).lightOf(0);
      expect(half.on, inExclusiveRange(0, 1));
      expect(half.colour, isSameColorAs(_violet));
      // A change in the middle goes on from there.
      await pump(t, [tent('Sam'), tent('Alex')]);
      expect(_tents(t).lightOf(0).on, closeTo(half.on, .001));
      await pump(t, [tent('Sam', _violet), tent('Alex')]);
      await t.pump(const Duration(milliseconds: 901));
      expect(_tents(t).lightOf(0), (on: 1.0, colour: _violet));
      expect(t.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('reduced motion: the end state at once', (t) async {
      await pump(t, [tent('Sam')], still: true);
      await pump(t, [tent('Sam', _violet)], still: true);
      expect(_tents(t).lightOf(0).on, 1);
      expect(t.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('buddies come and go: the tents follow without an error', (t) async {
      for (final n in [0, 3, 15, 5, 6, 1, 0]) {
        await pump(t, [for (var i = 0; i < n; i++) tent('B$i', i.isEven ? _violet : null)],
            stage: n == 0 ? BuddyStage.few : null);
        await t.pump(const Duration(milliseconds: 100));
        expect(t.takeException(), isNull, reason: '$n');
      }
      await t.pumpAndSettle();
    });

    testWidgets('the sky follows the clock by itself; nothing else is built again', (t) async {
      var now = DateTime(2026, 12, 29, 11, 59, 30);
      var builds = 0;
      _size(t, const Size(412, 915));
      await t.pumpWidget(MaterialApp(
        home: Builder(builder: (_) {
          builds++;
          return BuddyScene(stage: BuddyStage.few, tents: [tent('Sam')], clock: () => now);
        }),
      ));
      final before = _painters(t);
      expect((before.first as SkyPainter).sky, SceneSky.morning);
      now = DateTime(2026, 12, 29, 12, 0, 30);
      await t.pump(const Duration(minutes: 1));
      final after = _painters(t);
      expect((after.first as SkyPainter).sky, SceneSky.afternoon);
      expect(after[2], same(before[2]));
      expect(after[3], same(before[3]));
      expect(builds, 1);
      // Back from the background: straight away.
      now = DateTime(2026, 12, 29, 18);
      for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      await t.pump();
      expect((_painters(t).first as SkyPainter).sky, SceneSky.evening);
    });
  });

  group('the layout', () {
    setUpAll(loadRoboto); // real widths: the header's level row is tight

    Future<void> pump(WidgetTester t, int n,
        {Size size = const Size(376, 835),
        double text = 1,
        bool loading = false,
        AccentPalette palette = AccentPalette.emeraldInk,
        Set<String> onBreak = const {},
        String first = _long}) async {
      _size(t, size);
      final motion = HeaderMotion(const TestVSync())
        ..init(
            LevelInfo(
              level: 7,
              title: 'T',
              currentXp: 30,
              xpForThisLevel: 0,
              xpForNextLevel: 100,
              xpIntoCurrentLevel: 30,
              xpNeededForNext: 70,
              progressPercent: .3,
            ),
            120,
            sweep: false);
      final avatar = ValueNotifier<String?>(null);
      addTearDown(motion.dispose);
      addTearDown(avatar.dispose);
      await t.pumpWidget(ChangeNotifierProvider(
        create: (_) => AccentThemeProvider(),
        child: MaterialApp(
          theme: AppTheme.fromAccent(palette),
          home: MediaQuery(
            data: MediaQueryData(
                size: size, padding: const EdgeInsets.only(top: 41), textScaler: TextScaler.linear(text)),
            child: AppHeaderScope(
              motion: motion,
              avatarId: avatar,
              onAvatarTap: () {},
              onCoinsTap: () {},
              child: BuddiesLayout(
                header: const AppHeader(title: 'Buddies', actions: []),
                panel: (_) => n == 0 && !loading
                    ? ZeroBuddiesView(requests: 2, onInvite: () {}, onAddBuddies: () {})
                    : const SizedBox.expand(key: ValueKey('panel')),
                loading: loading,
                friends: [
                  for (var i = 0; i < n; i++)
                    {'id': 'b$i', 'friendship_id': 'f$i', 'display_name': i == 0 ? first : 'Buddy ${10 + i}'},
                ],
                inToday: const {'b0', 'b1', 'b2', 'gone'},
                onBreak: onBreak,
                streaks: const {},
                unread: const {},
                newest: {'f0': _night},
                ringColors: const {'b0': _violet},
                myId: _me,
                clock: () => _night,
              ),
            ),
          ),
        ),
      ));
      await t.pump(const Duration(seconds: 1));
    }

    Rect panel(WidgetTester t, int n) =>
        t.getRect(n == 0 ? find.byType(ZeroBuddiesView) : find.byKey(const ValueKey('panel')));

    for (final size in const [Size(376, 835), Size(412, 915), Size(360, 640)]) {
      for (final n in const [0, 1, 5, 6, 15]) {
        for (final text in const [1.0, 3.0]) {
          testWidgets('$n buddies on ${size.width.toInt()} x ${size.height.toInt()}, text x$text', (t) async {
            await pump(t, n, size: size, text: text);
            expect(t.takeException(), isNull, reason: 'nothing overflows');
            final k = size.width / 412;
            final top = panel(t, n).top;
            expect(top, closeTo(446 * size.width / 376, .1));
            expect(size.height - top, greaterThanOrEqualTo(200));
            expect(panel(t, n).bottom, size.height);

            final painter = _tents(t);
            final named = n.clamp(0, 5);
            for (var i = 0; i < named; i++) {
              final name = painter.nameText(i, k);
              final (_, y, _) = tentSlots(BuddyStage.of(n), n)[i];
              expect((y + 10) * k + name.height, lessThan(top), reason: 'name $i clears the panel');
              expect(name.width, lessThanOrEqualTo((n < 5 ? 96 : 80) * k));
              if (i == 0) expect(name.didExceedMaxLines, isTrue, reason: '40 letters are cut');
              name.dispose();
            }
            if (n == 0) return expect(find.byType(BuddiesHeadline), findsNothing);
            final headline = t.getRect(find.byType(BuddiesHeadline));
            expect(headline.top, closeTo(t.getRect(find.byType(AppHeader)).bottom, .1));
            expect(headline.bottom, lessThanOrEqualTo(330 * k + .1), reason: 'clear of the tents');
          });
        }
      }
    }

    testWidgets('the headline: first line, then the number 30 lower, 24 from the left', (t) async {
      await pump(t, 15);
      final under = t.getRect(find.byType(AppHeader)).bottom;
      expect(under, closeTo(145, 1), reason: "the owner's phone, status bar 41");
      final number = find.textContaining('of 15 are in', findRichText: true);
      expect(number, findsOneWidget);
      expect(t.widget<RichText>(number).text.toPlainText(), '3 of 15 are in');
      expect(t.getTopLeft(number), offsetMoreOrLessEquals(Offset(24, under + 30), epsilon: .5));
      expect(t.getTopLeft(find.text('Your buddies today')), offsetMoreOrLessEquals(Offset(24, under), epsilon: .5));
    });

    testWidgets('one buddy: "of 1 is in"', (t) async {
      await pump(t, 1);
      expect(find.textContaining('1 of 1 is in', findRichText: true), findsOneWidget);
    });

    testWidgets('more than 15: the camp for now, the headline counts everybody', (t) async {
      await pump(t, 40);
      expect(t.widget<BuddyScene>(find.byType(BuddyScene)).tents, hasLength(15));
      expect(find.textContaining('3 of 40 are in', findRichText: true), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('spoken: how many are in, then the named ones', (t) async {
      final sem = t.ensureSemantics();
      await pump(t, 6, first: 'Sam');
      expect(
          find.bySemanticsLabel('3 of 6 buddies are in today. Sam is in. Buddy 11 is in. Buddy 12 is in. '
              'Buddy 13 is not in yet. Buddy 14 is not in yet.'),
          findsOneWidget);
      await pump(t, 1, first: 'Sam');
      expect(find.bySemanticsLabel('1 of 1 buddy is in today. Sam is in.'), findsOneWidget);
      await pump(t, 0, loading: true);
      expect(find.bySemanticsLabel('Loading your buddies.'), findsOneWidget);
      sem.dispose();
    });

    testWidgets('on a break: spoken, dark with the shield, and not counted; a check-in counts first', (t) async {
      final sem = t.ensureSemantics();
      await pump(t, 5, first: 'Sam', onBreak: {'b1', 'b3', 'gone'});
      expect(
          find.bySemanticsLabel('3 of 5 buddies are in today. Sam is in. Buddy 11 is in. Buddy 12 is in. '
              'Buddy 13 is on a break today. Buddy 14 is not in yet.'),
          findsOneWidget);
      final tents = t.widget<BuddyScene>(find.byType(BuddyScene)).tents;
      expect([for (final x in tents) x.onBreak], [false, false, false, true, false]);
      expect([for (final x in tents) x.lit != null], [true, true, true, false, false]);
      expect(find.textContaining('3 of 5 are in', findRichText: true), findsOneWidget);
      sem.dispose();
    });

    testWidgets('loading: no tents and no number yet, rather than "no buddies"', (t) async {
      await pump(t, 0, loading: true);
      expect(t.widget<BuddyScene>(find.byType(BuddyScene)).tents, isEmpty);
      expect(find.byType(BuddiesHeadline), findsNothing);
    });

    testWidgets('a phone on its side and a tablet: no overflow, 200 of the list left', (t) async {
      for (final size in const [Size(835, 376), Size(800, 600), Size(800, 1280)]) {
        for (final text in const [1.0, 3.0]) {
          await pump(t, 15, size: size, text: text);
          expect(t.takeException(), isNull, reason: '$size x$text');
          expect(panel(t, 15).height, greaterThanOrEqualTo(199.9), reason: '$size x$text');
        }
      }
    });

    testWidgets('Signal Blue: the panel is midnight, a default ring stays the skin\'s own', (t) async {
      await pump(t, 5, palette: AccentPalette.signalBlue);
      final inside = t.element(find.byKey(const ValueKey('panel')));
      final c = AppColors.of(inside);
      expect((c.cardBackground, c.subtleText), (MidnightColors.card, MidnightColors.muted));
      expect(Theme.of(inside).colorScheme.onSurface, MidnightColors.text);
      expect(Theme.of(inside).colorScheme.primary, nightColors.avatarRing, reason: 'the shield on a row and on the scene');
      expect(c.avatarRing, AccentPalette.signalBlue.avatarRing);
      expect([for (final x in t.widget<BuddyScene>(find.byType(BuddyScene)).tents) x.lit],
          [_violet, AccentPalette.signalBlue.avatarRing, AccentPalette.signalBlue.avatarRing, null, null]);
      // The header's level text is read on the night scene.
      expect(AppColors.of(t.element(find.byType(AppHeader))).inkMuted, SceneColors.softText);
    });
  });

  group('on the page', () {
    setUpAll(() => FakeSupabaseInstance.init(_me));

    testWidgets('who is in, who is starred and the newest chat come from what the page loads', (t) async {
      _size(t, const Size(376, 835));
      final ids = {for (final n in ['Alex', 'Jo', 'Kim', 'Lee', 'Max', 'Sam']) n: 'id-$n'};
      Map<String, dynamic> team(String id, String name, int streak, bool starred) => {
            'team_id': 't$id',
            'streak_id': 's$id',
            'team_name': name,
            'team_emoji': 'x',
            'current_streak': streak,
            'best_streak': streak,
            'is_coach_max_team': id == _coach,
            'is_favorite': starred,
            'members': [
              {'user_id': _me, 'display_name': 'Me'},
              {'user_id': id, 'display_name': name},
            ],
            'today_check_ins': [],
          };
      FakeSupabaseInstance.reply = (req) {
        final q = req.url.queryParameters;
        return switch (req.url.pathSegments.last) {
          'friendships' when q['status'] == 'eq.pending' => [],
          'friendships' => [
              for (final MapEntry(key: n, value: id) in ids.entries)
                {'id': 'f$n', 'user_id': _me, 'friend_id': id, 'status': 'accepted'},
            ],
          'user_profiles' => [
              for (final MapEntry(key: n, value: id) in ids.entries) {'id': id, 'display_name': n},
            ],
          'get_user_streaks' => [
              team(_coach, 'Coach Max', 99, false),
              for (final (i, MapEntry(key: n, value: id)) in ids.entries.indexed) team(id, n, i, n == 'Lee'),
            ],
          'daily_team_checkins' => [
              {'user_id': ids['Sam']},
              {'user_id': ids['Lee']},
            ],
          'are_on_break_today' => [
              {'user_id': ids['Alex'], 'on_break': true},
            ],
          'chat_messages' when !q['select']!.contains('sender_id') => [
              {'friendship_id': 'fAlex', 'created_at': _night.toUtc().toIso8601String()},
            ],
          'user_inventory' => [
              {'user_id': ids['Sam'], 'shop_items': {'color_hex': '#A78BFA'}},
            ],
          _ => <Object>[],
        };
      };
      await t.pumpWidget(ChangeNotifierProvider(
        create: (_) => AccentThemeProvider(),
        child: MaterialApp(
          theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
          home: FriendsPageModern(showChat: true, now: () => _night),
        ),
      ));
      await t.pumpAndSettle();
      final scene = t.widget<BuddyScene>(find.byType(BuddyScene));
      expect(scene.stage, BuddyStage.camp);
      // Starred, then the newest chat, then the longest streak.
      expect([for (final x in scene.tents) x.name], ['Lee', 'Alex', 'Sam', 'Max', 'Kim', 'Jo']);
      expect([for (final x in scene.tents) x.lit],
          [AccentPalette.emeraldInk.avatarRing, null, _violet, null, null, null]);
      expect([for (final x in scene.tents) if (x.onBreak) x.name], ['Alex']);
      expect(find.textContaining('2 of 6 are in', findRichText: true), findsOneWidget, reason: 'no Coach Max');
    });
  });
}
