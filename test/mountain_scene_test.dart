import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/home/buddy_wheel.dart';
import 'package:gym_buddy_app/home/glass_card.dart';
import 'package:gym_buddy_app/home/mountain_scene.dart';
import 'package:gym_buddy_app/home/scene_colors.dart';
import 'package:gym_buddy_app/home_screen.dart';
import 'package:gym_buddy_app/theme/accent_theme_provider.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/app_header.dart';
import 'package:gym_buddy_app/widgets/header_motion.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/fake_supabase_instance.dart';

const _me = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const _coach = '00000000-0000-0000-0000-000000000001';
const _green = Color(0xFF50C878); // the default ring
const _violet = Color(0xFFA78BFA); // Sam's ring

SceneGlow _glow(WidgetTester t) => t
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((p) => p.painter)
    .whereType<BehindRidgePainter>()
    .single
    .glow
    .value;

SceneLights _lights(WidgetTester t) => t.widget<MountainScene>(find.byType(MountainScene)).lights;

void main() {
  test('the shapes are the ones in the spec', () {
    final spec = File('dev/home_mountain_spec.md').readAsStringSync();
    const s = kSceneShapes;
    for (final d in [
      s.farRidge, s.snowLeft, s.snowRight, s.leftPeak, s.rightPeak, //
      s.nearHill, s.lowHill1, s.lowHill2, s.lowHill3,
    ]) {
      expect(spec, contains(d));
    }
  });

  test('what a screen reader says', () {
    expect(sceneLabel(meIn: true, buddy: 'Sam', buddyIn: false), 'You are in. Sam is not in yet.');
    expect(sceneLabel(meIn: false, buddy: 'Sam', buddyIn: true), 'You are not in yet. Sam is in.');
    expect(sceneLabel(meIn: false, buddyIn: false), 'You are not in yet.');
  });

  group('the scene alone', () {
    Future<void> pump(WidgetTester t, SceneLights lights,
        {Size size = const Size(412, 915), bool still = false}) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MediaQuery(
        data: MediaQueryData(size: size, disableAnimations: still, textScaler: const TextScaler.linear(3)),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: RepaintBoundary(key: const ValueKey('shot'), child: MountainScene(lights: lights)),
        ),
      ));
    }

    Future<Color Function(int, int)> pixels(WidgetTester t) async {
      final box = t.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('shot')));
      final (bytes, w) = (await t.runAsync(() async {
        final image = await box.toImage();
        return ((await image.toByteData(format: ui.ImageByteFormat.rawRgba))!, image.width);
      }))!;
      return (x, y) {
        final i = (y * w + x) * 4;
        return Color.fromARGB(255, bytes.getUint8(i), bytes.getUint8(i + 1), bytes.getUint8(i + 2));
      };
    }

    const both = (me: _green, buddy: _violet, label: null);

    testWidgets('fades to both lights in 0.9 s, then back out in the same colours', (t) async {
      await pump(t, kNoLights);
      expect((_glow(t).me, _glow(t).buddy, _glow(t).both), (0, 0, 0));
      await pump(t, both);
      await t.pump(const Duration(milliseconds: 100));
      final half = _glow(t);
      expect(half.me, inExclusiveRange(0, 1));
      expect(half.meColor, isSameColorAs(_green));
      expect(half.buddyColor, isSameColorAs(_violet));
      await t.pump(const Duration(milliseconds: 801));
      expect((_glow(t).me, _glow(t).buddy, _glow(t).both), (1, 1, 1));

      await pump(t, (me: _green, buddy: null, label: null));
      await t.pump(const Duration(milliseconds: 100));
      expect(_glow(t).me, 1);
      expect(_glow(t).both, inExclusiveRange(0, 1));
      expect(_glow(t).buddyColor, isSameColorAs(_violet));
      await t.pumpAndSettle();
      expect((_glow(t).me, _glow(t).buddy, _glow(t).both), (1, 0, 0));
    });

    testWidgets('a change in the middle of a fade goes on from there', (t) async {
      await pump(t, kNoLights);
      await pump(t, both);
      await t.pump(const Duration(milliseconds: 100));
      final before = _glow(t).me;
      await pump(t, kNoLights);
      expect(_glow(t).me, closeTo(before, .001));
      await t.pumpAndSettle();
      expect(_glow(t).me, 0);
    });

    testWidgets('reduced motion: the end state at once', (t) async {
      await pump(t, kNoLights, still: true);
      await pump(t, both, still: true);
      expect((_glow(t).me, _glow(t).buddy, _glow(t).both), (1, 1, 1));
      expect(t.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('only the light layers repaint during a fade', (t) async {
      await pump(t, kNoLights);
      await pump(t, both);
      final paints = find.descendant(of: find.byType(MountainScene), matching: find.byType(CustomPaint));
      final boxes = t.renderObjectList<RenderCustomPaint>(paints).toList();
      expect(boxes, hasLength(6));
      expect([for (final b in boxes) b.parent is RenderRepaintBoundary], everyElement(isTrue));
      // A layer repaints when its painter says so (CustomPainter.repaint).
      final painters = [for (final b in boxes) b.painter!];
      final repainted = <int>{};
      for (var i = 0; i < painters.length; i++) {
        painters[i].addListener(() => repainted.add(i));
      }
      await t.pump(const Duration(milliseconds: 50));
      expect(repainted, {1, 3, 5});
      await t.pumpAndSettle();
    });

    for (final size in const [Size(360, 640), Size(412, 915), Size(360, 1000), Size(800, 1280)]) {
      testWidgets('fills ${size.width.toInt()} x ${size.height.toInt()}, dark and lit', (t) async {
        final (w, h) = (size.width.toInt(), size.height.toInt());
        final k = size.width / 412;
        (int, int) at(double x, double y) => ((x * k).round(), (y * k).round());

        await pump(t, kNoLights, size: size);
        var px = await pixels(t);
        final top = px(w ~/ 2, 0);
        expect(top.computeLuminance(), lessThan(.01));
        final (vx, vy) = at(206, 440);
        final (lx, ly) = at(95, 420); // the lit side of the left peak
        final (rx, ry) = at(330, 400);
        final valley = px(vx, vy), left = px(lx, ly), right = px(rx, ry);
        if (h / k > 915) expect(px(w ~/ 2, h - 1), SceneColors.lowHill3);
        expect(px(0, h - 1).computeLuminance(), lessThan(.05));

        await pump(t, both, size: size, still: true);
        px = await pixels(t);
        expect(px(vx, vy).computeLuminance(), greaterThan(valley.computeLuminance() + .3));
        expect(px(lx, ly).g, greaterThan(left.g + .1)); // my green
        expect(px(rx, ry).b, greaterThan(right.b + .1)); // Sam's violet
        expect(t.takeException(), isNull);
      });
    }
  });

  group('on Home', () {
    setUpAll(() => FakeSupabaseInstance.init(_me));

    Map<String, dynamic> team(String buddy, int streak, List<String> inToday) => {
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
              'display_name': buddy == _coach ? 'Coach Max' : 'Sam',
              'is_coach_max': buddy == _coach,
            },
          ],
          'today_check_ins': [
            for (final id in inToday)
              {'user_id': id, 'checked_in_at': DateTime.now().toUtc().toIso8601String()},
          ],
        };

    // Wheel: [Sam, Coach Max, Add Buddy].
    Future<void> open(WidgetTester t,
        {List<String> sam = const [],
        List<String> coach = const [],
        AccentPalette palette = AccentPalette.emeraldInk,
        Size size = const Size(600, 2000),
        double text = 1}) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      FakeSupabaseInstance.reply = (req) => switch (req.url.pathSegments.last) {
            'get_user_streaks' => [team('sam', 14, sam), team(_coach, 9, coach)],
            'get_my_profile' => {'preferred_streak_sort': null, 'current_weekly_goal': 2},
            'user_inventory' => [
                {'user_id': 'sam', 'shop_items': {'color_hex': '#A78BFA'}},
              ],
            _ => <Object>[],
          };
      final theme = AccentTheme.values.singleWhere((e) => AccentPalette.forTheme(e) == palette);
      await (await SharedPreferences.getInstance()).setString('accent_theme', theme.name);
      final skin = AccentThemeProvider();
      await t.pumpWidget(ChangeNotifierProvider.value(
        value: skin,
        child: MaterialApp(
          theme: AppTheme.fromAccent(palette),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
            child: child!,
          ),
          home: DashboardPage(
            headerMotion: HeaderMotion(const TestVSync()),
            headerAvatar: ValueNotifier<String?>(null),
          ),
        ),
      ));
      // Never pumpAndSettle: Coach Max animates for as long as he is focused.
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> close(WidgetTester t) async {
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 10));
    }

    Future<void> swipeTo(WidgetTester t, int page) async {
      t.widget<BuddyWheel>(find.byType(BuddyWheel)).controller.jumpToPage(page);
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    for (final (who, inToday, me, buddy, label) in [
      ('nobody', <String>[], null, null, 'You are not in yet. Sam is not in yet.'),
      ('me', [_me], _green, null, 'You are in. Sam is not in yet.'),
      ('my buddy', ['sam'], null, _violet, 'You are not in yet. Sam is in.'),
      ('both', [_me, 'sam'], _green, _violet, 'You are in. Sam is in.'),
    ]) {
      testWidgets('$who in: the lights, in the ring colours, and the words', (t) async {
        await open(t, sam: inToday);
        expect(_lights(t), (me: me, buddy: buddy, label: label));
        expect(find.bySemanticsLabel(label), findsOneWidget);
        await close(t);
      });
    }

    testWidgets('they follow the streak on screen, and Add Buddy has none', (t) async {
      await open(t, sam: ['sam'], coach: [_me, _coach]);
      expect((_lights(t).me, _lights(t).buddy), (null, _violet));
      await swipeTo(t, 10081);
      expect((_lights(t).me, _lights(t).buddy), (_green, SceneColors.coachMax));
      expect(_lights(t).label, 'You are in. Coach Max is in.');
      expect(_glow(t).both, 1);
      await swipeTo(t, 10082);
      expect(_lights(t), kNoLights);
      expect(_glow(t).both, 0);
      await close(t);
    });

    testWidgets("a buddy's live check-in lights their side", (t) async {
      await open(t, sam: [_me]);
      expect(_lights(t).buddy, isNull);
      final now = DateTime.now();
      // ignore: invalid_use_of_internal_member
      Supabase.instance.client.getChannels().lastWhere((c) => c.topic.endsWith('dashboard_checkins')).trigger('postgres_changes', {
        'event': 'INSERT',
        'eventType': 'INSERT',
        'schema': 'public',
        'table': 'daily_team_checkins',
        'commit_timestamp': now.toIso8601String(),
        'errors': null,
        'old': <String, dynamic>{},
        'new': {
          'team_streak_id': 'ssam',
          'user_id': 'sam',
          'check_in_date': DateTime(now.year, now.month, now.day).toIso8601String().split('T')[0],
          'check_in_time': now.toUtc().toIso8601String(),
        },
      });
      await t.pump();
      expect((_lights(t).me, _lights(t).buddy), (_green, _violet));
      await t.pump(const Duration(milliseconds: 450));
      await t.pump(const Duration(milliseconds: 460));
      expect(_glow(t).both, 1);
      await close(t);
    });

    testWidgets('360 wide: every tray card is one glass card, and fits', (t) async {
      await open(t, sam: [_me], size: const Size(360, 800));
      final tray = t.widgetList<PageView>(find.byType(PageView)).last.controller!;
      for (var page = 0; page < 3; page++) {
        tray.jumpToPage(page);
        await t.pump();
        expect(find.byType(GlassCard), findsOneWidget, reason: 'page $page');
        expect(t.takeException(), isNull, reason: 'page $page');
      }
      await close(t);
    });

    for (final palette in const [
      AccentPalette.emeraldInk,
      AccentPalette.signalBlue,
      AccentPalette.limeSpark,
    ]) {
      testWidgets('${palette.name}: text on the scene and the glass can be read', (t) async {
        await open(t, palette: palette, size: const Size(412, 915));
        double onNight(Color c) => AppColors.contrastRatio(c, SceneColors.nightSky.last);
        t.widget<Text>(find.text('14 day streak')).textSpan!.visitChildren((span) {
          expect(onNight(span.style!.color!), greaterThan(4.5), reason: span.toPlainText());
          return true;
        });
        expect(onNight(DefaultTextStyle.of(t.element(find.text('Take a break day'))).style.color!),
            greaterThan(4.5));
        expect(AppColors.contrastRatio(t.widget<Text>(find.text('Sam')).style!.color!, SceneColors.nameplate),
            greaterThan(4.5));
        final header = t.element(find.descendant(of: find.byType(AppHeader), matching: find.byType(Stack)).first);
        // The header lies at the top, where the sky is darker than nightSky[1].
        expect(AppColors.contrastRatio(AppColors.of(header).inkMuted, SceneColors.nightSky[1]), greaterThan(4.5));

        final glass = find.byType(GlassCard);
        expect(glass, findsOneWidget);
        final titles = t
            .widgetList<Text>(find.descendant(of: glass, matching: find.byType(Text)))
            .where((x) => x.data == 'THIS WEEK' || x.data == '0/7 days');
        expect(titles, hasLength(2));
        for (final x in titles) {
          expect(AppColors.contrastRatio(x.style!.color!, SceneColors.glass), greaterThan(4.5), reason: x.data);
        }
        expect(t.takeException(), isNull);
        await close(t);
      });
    }
  });
}
