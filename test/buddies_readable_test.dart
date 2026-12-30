import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/home/buddy_painter.dart';
import 'package:gym_buddy_app/home/buddy_scene.dart';
import 'package:gym_buddy_app/home/buddy_scene_logic.dart';
import 'package:gym_buddy_app/home/buddy_stars.dart';
import 'package:gym_buddy_app/home/mountain_scene.dart';
import 'package:gym_buddy_app/home/scene_colors.dart';
import 'package:gym_buddy_app/services/chat_service.dart' show ChatService;
import 'package:gym_buddy_app/services/level_service.dart';
import 'package:gym_buddy_app/theme/accent_theme_provider.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/add_buddies_button.dart';
import 'package:gym_buddy_app/widgets/app_header.dart';
import 'package:gym_buddy_app/widgets/buddy_chat_row.dart';
import 'package:gym_buddy_app/widgets/friends_page_modern.dart';
import 'package:gym_buddy_app/widgets/header_motion.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/contrast.dart';
import 'support/fake_supabase_instance.dart';
import 'support/roboto.dart';

const _me = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const _coach = '00000000-0000-0000-0000-000000000001';
const _names = ['Sam', 'Alex', 'Jo', 'Kim', 'Alexandra Montgomery-Featherstonehaugh Jr', 'Max', 'Lee'];
String _id(int i) => 'bbbbbbbb-000$i-4aaa-8aaa-aaaaaaaaaaaa';

/// The whole Buddies tab, with the header as in the app: does it fit, can it
/// be read, and in what order is it read out.
void main() {
  setUpAll(() async {
    await FakeSupabaseInstance.init(_me);
    await loadRoboto();
  });

  late bool known;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ChatService.session = null;
    known = true;
    Map<String, dynamic> team(String id, String name, int streak, {bool isIn = false}) => {
          'team_id': 't$id',
          'streak_id': 's$id',
          'team_name': name,
          'team_emoji': 'x',
          'current_streak': streak,
          'best_streak': streak,
          'is_coach_max_team': id == _coach,
          'members': [
            {'user_id': _me, 'display_name': 'Me'},
            {'user_id': id, 'display_name': name},
          ],
          'today_check_ins': [
            if (isIn) {'user_id': id, 'checked_in_at': '2026-12-30T09:00:00Z'},
          ],
        };
    FakeSupabaseInstance.reply = (req) => switch (req.url.pathSegments.last) {
          'friendships' when req.url.queryParameters['status'] == 'eq.accepted' => [
              for (var i = 0; i < _names.length; i++)
                {'id': 'f$i', 'user_id': _me, 'friend_id': _id(i), 'status': 'accepted'},
            ],
          'friendships' => [
              for (var i = 0; i < 3; i++) {'id': 'p$i'},
            ],
          'user_profiles' => [
              for (var i = 0; i < _names.length; i++) {'id': _id(i), 'display_name': _names[i]},
            ],
          'get_user_streaks' => [
              team(_coach, 'Coach Max', 9),
              for (var i = 0; i < _names.length; i++) team(_id(i), _names[i], 140 - i, isIn: i.isEven),
            ],
          'daily_team_checkins' when !known => http.Response('{}', 500, request: req),
          'daily_team_checkins' => [
              for (var i = 0; i < _names.length; i += 2) {'user_id': _id(i)},
            ],
          'are_on_break_today' => [
              {'user_id': _id(3), 'on_break': true},
            ],
          _ => <Object>[],
        };
  });

  Future<void> pump(WidgetTester t,
      {Size size = const Size(376, 835),
      double text = 1,
      bool bold = false,
      AccentPalette palette = AccentPalette.emeraldInk,
      int hour = 19}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    final bars = FakeViewPadding(top: size.width > size.height ? 24 : 41, bottom: 86);
    t.view.padding = bars;
    t.view.viewPadding = bars;
    addTearDown(t.view.reset);
    final motion = HeaderMotion(const TestVSync())
      ..init(
          LevelInfo(
              level: 27, title: 'T', currentXp: 3000, xpForThisLevel: 0, xpForNextLevel: 5000, //
              xpIntoCurrentLevel: 3000, xpNeededForNext: 2000, progressPercent: .6),
          99999, sweep: false);
    SharedPreferences.setMockInitialValues({
      'accent_theme': AccentTheme.values.singleWhere((e) => AccentPalette.forTheme(e) == palette).name,
    });
    await t.pumpWidget(ChangeNotifierProvider(
      key: UniqueKey(),
      create: (_) => AccentThemeProvider(),
      child: MaterialApp(
        theme: AppTheme.fromAccent(palette),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text), boldText: bold),
          child: child!,
        ),
        home: AppHeaderScope(
          motion: motion,
          avatarId: ValueNotifier(null),
          onAvatarTap: () {},
          onCoinsTap: () {},
          child: FriendsPageModern(now: () => DateTime(2026, 12, 30, hour)),
        ),
      ),
    ));
    await t.pumpAndSettle();
  }

  final handle = find.byKey(const ValueKey('panelHandle'));
  final surface = find.byKey(const ValueKey('panelSurface'));

  for (final size in const [
    Size(360, 640), Size(376, 835), Size(412, 1000), Size(800, 1280), //
    Size(640, 360), Size(835, 376), Size(1280, 800),
  ]) {
    testWidgets('${size.width.toInt()} x ${size.height.toInt()}: fits at rest and open, bold and at every text size',
        (t) async {
      for (final text in [1.0, 2.0, 3.2]) {
        for (final bold in [false, true]) {
          for (known in [true, false]) {
            final why = 'x$text, bold $bold, known $known';
            await pump(t, size: size, text: text, bold: bold);
            expect(t.takeException(), isNull, reason: why);
            expect(find.byType(BuddyChatRow), findsWidgets, reason: why);
            expect(t.getRect(surface).bottom - t.getRect(surface).top, greaterThan(150), reason: why);
            if (handle.evaluate().isEmpty) continue;
            await t.tap(handle);
            await t.pumpAndSettle();
            await t.fling(surface, const Offset(0, -400), 2000);
            await t.pumpAndSettle();
            expect(t.takeException(), isNull, reason: '$why, open');
          }
        }
      }
    });
  }

  testWidgets('read out from top to bottom; the scene is one stop', (t) async {
    final sem = t.ensureSemantics();
    await pump(t);
    final said = <String>[];
    void walk(SemanticsNode n) {
      if (n.label.isNotEmpty) said.add(n.label);
      n.debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder).forEach(walk);
    }

    walk(t.getSemantics(find.byType(Scaffold).first));
    int at(Pattern p) => said.indexWhere((s) => s.startsWith(p));
    final order = [
      at('Profile'), at('Coins 99999'), at('Search buddies'), at('Add buddies, 3 requests waiting'), //
      at('4 of 7 buddies are in today.'), at('Open the chat list'), at('Chats'), at(RegExp('Sam. Streak')),
    ];
    expect(order, isNot(contains(-1)), reason: '$said');
    expect(order, [...order]..sort(), reason: '$said');
    expect(said, isNot(contains('3')), reason: 'the badge is part of the button');
    expect(
        said[at('4 of 7')],
        '4 of 7 buddies are in today. Sam is in. Alex is not in yet. Jo is in. Kim is on a break today. '
        '${_names[4]} is in.');
    sem.dispose();
  });

  testWidgets('the request badge: one or more, and red as in the design on every skin', (t) async {
    for (final palette in [AccentPalette.emeraldInk, AccentPalette.signalBlue, AccentPalette.limeSpark]) {
      for (final (n, words) in [
        (0, 'Add buddies & requests'),
        (1, 'Add buddies, 1 request waiting'),
        (12, 'Add buddies, 12 requests waiting'),
      ]) {
        var taps = 0;
        await t.pumpWidget(ChangeNotifierProvider(
          create: (_) => AccentThemeProvider(),
          child: MaterialApp(
            theme: AppTheme.fromAccent(palette),
            home: Scaffold(body: Center(child: AddBuddiesButton(requests: n, onTap: () => taps++))),
          ),
        ));
        await t.pumpAndSettle();
        expect(find.bySemanticsLabel(words), findsOneWidget);
        final badge = find.text('$n');
        expect(badge, n == 0 ? findsNothing : findsOneWidget);
        if (n == 0) continue;
        final box = t.widget<Container>(find.ancestor(of: badge, matching: find.byType(Container)).first);
        expect((box.decoration! as BoxDecoration).color, const Color(0xFFF87171));
        await t.tapAt(t.getCenter(badge));
        expect(taps, 1);
      }
    }
  });

  group('4.5 to 1', () {
    for (final palette in [AccentPalette.emeraldInk, AccentPalette.signalBlue, AccentPalette.limeSpark]) {
      for (final hour in [8, 14, 19, 23]) {
        testWidgets('${palette.name}, $hour:00: every text on the scene and the panel', (t) async {
          await pump(t, palette: palette, hour: hour);
          var seen = await worstContrasts(t, stray: 1);
          for (final text in ['Your buddies today', '4', 'LV 27', '99999', 'Chats', 'Alex', 'Tap to chat']) {
            expect(seen, contains(text));
          }
          seen.forEach((text, ratio) => expect(ratio, greaterThan(4.5), reason: text));
          await t.tap(handle); // see-through now
          await t.pumpAndSettle();
          seen = await worstContrasts(t, stray: 1);
          seen.forEach((text, ratio) => expect(ratio, greaterThan(4.5), reason: '$text, panel open'));
        });
      }
    }

    // The names are painted, not texts: the letters' own pixels, on the scene
    // with the soft shadow that belongs to them.
    testWidgets('the painted names, in every sky, on a lit and on a dark place', (t) async {
      await t.runAsync(() async {
        const size = Size(412, 915);
        double light(ByteData d, int i) =>
            Color.fromARGB(255, d.getUint8(i), d.getUint8(i + 1), d.getUint8(i + 2)).computeLuminance();
        for (final (count, stage) in [
          (5, BuddyStage.few),
          (15, BuddyStage.camp),
          (5, BuddyStage.village),
          (5, BuddyStage.stars),
        ]) {
          for (final hour in [8, 14, 19, 23]) {
            for (final lit in [true, false]) {
              Future<ByteData> draw({required bool glyphs}) async {
                final recorder = ui.PictureRecorder();
                final c = Canvas(recorder);
                final state = [for (var i = 0; i < count; i++) (on: lit ? 1.0 : 0.0, colour: const Color(0xFFFFFFFF) as Color?)];
                final buddies = [for (var i = 0; i < count; i++) (name: 'Montgomery', lit: null as Color?, onBreak: false)];
                const fade = AlwaysStoppedAnimation(1.0);
                const style = TextStyle(fontFamily: 'Roboto');
                final NamedPainter painter = stage == BuddyStage.stars
                    ? StarsPainter(
                        buddies: buddies, from: state, to: state, fade: fade, nameStyle: style, //
                        textScaler: TextScaler.noScaling, pixelRatio: 1)
                    : TentsPainter(
                        stage: stage, buddies: buddies, from: state, to: state, fade: fade, nameStyle: style, //
                        textScaler: TextScaler.noScaling, pixelRatio: 1);
                if (glyphs) {
                  c.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF000000));
                } else {
                  final sky = SceneSky.at(DateTime(2026, 12, 30, hour));
                  const night = Rect.fromLTWH(0, 0, 412, 470);
                  sky == SceneSky.night
                      ? c.drawRect(night, downPaint(night, SceneColors.buddiesNight, const [0, .6, 1]))
                      : SkyPainter(sky).paint(c, size);
                  BuddyGroundPainter(stage).paint(c, size);
                }
                if (glyphs) {
                  painter.draw(Canvas(ui.PictureRecorder()), 915); // for the places
                  for (var i = 0; i < 5; i++) {
                    final text = painter.nameText(i, 1);
                    text.paint(c, painter.nameTops[i] - Offset(text.width / 2, 0));
                  }
                } else {
                  painter.paint(c, size); // as the app: halo and all
                }
                final image = await recorder.endRecording().toImage(412, 915);
                return (await image.toByteData())!;
              }

              final scene = await draw(glyphs: false), glyphs = await draw(glyphs: true);
              final ink = (lit ? SceneColors.cream : SceneColors.nameDark).computeLuminance();
              var pixels = 0;
              final ratios = <double>[];
              // What a letter is read against: the bare pixels beside it.
              for (var i = 0; i < scene.lengthInBytes; i += 4) {
                if (glyphs.getUint8(i) < 150) continue;
                pixels++;
                for (final d in [-8, -4, 4, 8, -412 * 4, 412 * 4]) {
                  if (glyphs.getUint8(i + d) > 0) continue;
                  final beside = light(scene, i + d);
                  ratios.add((math.max(ink, beside) + .05) / (math.min(ink, beside) + .05));
                }
              }
              expect(pixels, greaterThan(500));
              ratios.sort(); // but one: a line of the stars touches one letter
              expect(ratios[1], greaterThan(4.5), reason: '${stage.name}, $hour:00, ${lit ? 'in' : 'not in'}');
            }
          }
        }
      });
    });
  });
}
