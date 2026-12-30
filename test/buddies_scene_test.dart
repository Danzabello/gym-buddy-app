import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:gym_buddy_app/home/buddies_chats.dart';
import 'package:gym_buddy_app/home/buddies_layout.dart';
import 'package:gym_buddy_app/home/buddies_search.dart';
import 'package:gym_buddy_app/home/buddies_preview.dart';
import 'package:gym_buddy_app/home/buddy_houses.dart';
import 'package:gym_buddy_app/home/buddy_mock_data.dart';
import 'package:gym_buddy_app/home/buddy_painter.dart';
import 'package:gym_buddy_app/home/buddy_scene.dart';
import 'package:gym_buddy_app/home/buddy_scene_logic.dart';
import 'package:gym_buddy_app/home/buddy_scene_shapes.dart';
import 'package:gym_buddy_app/home/buddy_sky.dart';
import 'package:gym_buddy_app/home/buddy_stars.dart';
import 'package:gym_buddy_app/home/dashboard_clock.dart' show Clock;
import 'package:gym_buddy_app/home/mountain_scene.dart';
import 'package:gym_buddy_app/home/scene_colors.dart';
import 'package:gym_buddy_app/services/level_service.dart';
import 'package:gym_buddy_app/services/team_streak_service.dart' show TeamStreak;
import 'package:gym_buddy_app/theme/accent_theme_provider.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/theme/keeper_colors.dart' show borderColors;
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
StarsPainter _stars(WidgetTester t) => _painters(t).whereType<StarsPainter>().single;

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

  group('a crowd on a few places', () {
    List<Color?> crowd(int lit, int all) => [for (var i = 0; i < all; i++) i < lit ? _violet : null];
    int lit(List<Color?> lights) => lights.where((c) => c != null).length;

    test('room for everybody: one each, at their own place', () {
      final all = [_violet, null, _violet];
      expect(crowdLights(all, 55), all);
      expect(crowdLights(crowd(20, 55), 55), crowd(20, 55));
    });

    test('more: the same share in and not in, at least one of each', () {
      for (final (yes, all, want) in [(315, 495, 35), (1, 900, 1), (899, 900, 54), (0, 400, 0), (400, 400, 55), (28, 56, 28)]) {
        final lights = crowdLights(crowd(yes, all), 55);
        expect(lights, hasLength(55));
        expect(lit(lights), want, reason: '$yes of $all');
        expect(lights.take(want), everyElement(isNotNull), reason: 'the first places');
      }
    });

    test('a check-in lights one more place at most and puts none out', () {
      final all = List<Color?>.filled(120, null);
      var before = crowdLights(all, 55);
      for (var i = 0; i < 120; i++) {
        all[i * 7 % 120] = borderColors.values.elementAt(i % 8);
        final now = crowdLights(all, 55);
        expect(lit(now) - lit(before), inInclusiveRange(0, 1));
        expect([for (var j = 0; j < 55; j++) if (before[j] != null && now[j] == null) j], isEmpty);
        expect(now.nonNulls, everyElement(isIn(all.nonNulls)), reason: 'a ring colour of somebody who is in');
        before = now;
      }
    });
  });

  test('no text of the scene has a text shadow: Impeller leaves those of single characters behind', () {
    for (final f in Directory('lib/home').listSync().whereType<File>()) {
      if (f.path.contains('/buddy_')) expect(f.readAsStringSync(), isNot(contains(RegExp(r'^\s+shadows:', multiLine: true))), reason: f.path);
    }
  });

  group('the scene', () {
    Future<void> pump(WidgetTester t, List<SceneBuddy> tents,
        {BuddyStage? stage, bool still = false, Clock? clock}) async {
      _size(t, const Size(412, 915));
      await t.pumpWidget(MediaQuery(
        data: MediaQueryData(size: const Size(412, 915), disableAnimations: still),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: RepaintBoundary(
            key: const ValueKey('shot'),
            child: BuddyScene(
                stage: stage ?? BuddyStage.of(tents.length), buddies: tents, clock: clock ?? () => _night),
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

    SceneBuddy tent(String name, [Color? lit, bool onBreak = false]) => (name: name, lit: lit, onBreak: onBreak);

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

    testWidgets('camp: five named in front, small ones behind in the order of the mockup', (t) async {
      for (final n in [6, 15]) {
        await pump(t, [for (var i = 0; i < n; i++) tent('B$i', i == 0 || i == 5 ? _violet : null)]);
        await t.pump(const Duration(seconds: 1));
        final px = await pixels(t);
        expect(px(42 - 14, 445), isSameColorAs(_violet, threshold: .02)); // front slot 1
        expect(px(124 - 14, 445), isSameColorAs(SceneColors.tentDark, threshold: .02));
        for (final (i, slot) in kCampFill.indexed) {
          final (x, y, scale) = kCampSlots[slot];
          final door = px(x.round(), (y - 14 * scale).round());
          if (i >= n - 5) {
            expect(door, isNot(isSameColorAs(SceneColors.tentDoorDark, threshold: .05)), reason: 'of $n, no tent $i');
          } else {
            expect(door, isSameColorAs(i == 0 ? SceneColors.tentDoorLit : SceneColors.tentDoorDark, threshold: .05),
                reason: 'of $n, tent $i');
          }
        }
      }
      expect(kCampSlots[kCampFill.first].$1, 172, reason: 'the first one stands near the middle');
    });

    testWidgets('village: houses in the order of the mockup, 35 at most, lit by their owner', (t) async {
      for (final (n, houses) in [(16, 11), (40, 35), (50, 35)]) {
        final all = [for (var i = 0; i < n; i++) tent('B$i', i >= 5 && i.isOdd ? _violet : null)];
        await pump(t, all);
        await t.pump(const Duration(seconds: 1));
        expect(_tents(t).to, hasLength(5));
        final lights = _painters(t).whereType<HousesPainter>().single.to;
        expect(lights, hasLength(houses));
        expect(lights.where((l) => l.on == 1), hasLength(18 * houses ~/ 35 + (n == 16 ? 1 : 0)), reason: '$n');
        final px = await pixels(t);
        for (final (i, slot) in kHouseFill.indexed) {
          final (x, y, scale) = kHouseSlots[slot];
          final roof = px(x.round(), (y - 15 * scale).round());
          if (i >= houses) {
            expect(roof, isNot(isSameColorAs(SceneColors.roofDark, threshold: .02)), reason: 'of $n, no house $i');
          } else {
            expect(roof, isSameColorAs(lights[i].on == 1 ? _violet : SceneColors.roofDark, threshold: .02),
                reason: 'of $n, house $i');
          }
        }
        for (final (x, y, scale) in kHouseSlots.skip(35)) {
          final roof = px(x.round(), (y - 15 * scale).round());
          expect(roof, isNot(isSameColorAs(SceneColors.roofDark, threshold: .02)), reason: 'no fourth row');
          expect(roof, isNot(isSameColorAs(_violet, threshold: .02)), reason: 'no fourth row');
        }
        // In front of the houses still the five.
        expect(px(42 - 14, 445), isSameColorAs(SceneColors.tentDark, threshold: .02));
      }
    });

    testWidgets('stars: five on the constellation, at most 55 others and only on the places of the mockup', (t) async {
      for (final (n, others) in [(51, 46), (60, 55), (61, 55), (500, 55)]) {
        await pump(t, [for (var i = 0; i < n; i++) tent('B$i', i.isEven ? _violet : null)]);
        await t.pump(const Duration(seconds: 1));
        final lights = _stars(t).to;
        expect(lights, hasLength(5 + others));
        final px = await pixels(t);
        for (final (i, (x, y)) in kConstellation.indexed) {
          expect(px(x.round(), y.round()),
              isSameColorAs(i.isEven ? SceneColors.sunCore : SceneColors.starDim, threshold: .03), reason: 'named $i');
        }
        for (final (i, (x, y)) in kStarSlots.take(others).indexed) {
          final on = lights[5 + i].on == 1;
          if (n <= 60) expect(on, (5 + i).isEven, reason: 'one each');
          expect(px(x.round(), y.round()), isSameColorAs(on ? SceneColors.sunCore : SceneColors.starDim, threshold: .1),
              reason: 'of $n, star $i');
        }
        // The ring colour round a named one that is in, none round one that is not.
        expect(px(44, 384).b, greaterThan(px(122, 336).b + .15));
      }
    });

    testWidgets('the preview at 500 is the mockup: 35 stars and 20 dots, in ring colours', (t) async {
      await pump(t, BuddiesPreview.madeUp(500));
      final others = _stars(t).to.skip(5);
      expect(others.where((l) => l.on == 1), hasLength(35));
      expect(others.where((l) => l.on == 0), hasLength(20));
      expect({for (final l in others) ?l.colour}, hasLength(greaterThan(5)));
    });

    testWidgets('a check-in among the stars changes that one alone', (t) async {
      List<SceneBuddy> of(Set<int> lit) => [for (var i = 0; i < 60; i++) tent('B$i', lit.contains(i) ? _violet : null)];
      await pump(t, of({7}));
      final before = await pixels(t);
      await pump(t, of({7, 30}));
      final old = _painters(t);
      await t.pump(const Duration(seconds: 1));
      expect(_painters(t), old, reason: 'the fade builds nothing');
      final after = await pixels(t);
      final (x, y) = kStarSlots[25];
      final at = Offset(x, y);
      expect(after(at.dx.round(), at.dy.round()), isSameColorAs(SceneColors.sunCore, threshold: .06));
      for (var x = 0; x < 412; x += 2) {
        for (var y = 250; y < 480; y += 2) {
          if ((Offset(x + .5, y + .5) - at).distance > 11) {
            expect(after(x, y), isSameColorAs(before(x, y), threshold: .001), reason: '$x, $y');
          }
        }
      }
    });

    testWidgets('Milky Way: the five, the bright band and the dust of the mockup, and nobody else', (t) async {
      final all = [for (var i = 0; i < 1200; i++) tent('B$i', i >= 5 ? _violet : null)];
      double light(Color Function(int, int) px) {
        var sum = 0.0;
        // Along the band above the stars: 23 degrees up to the right.
        for (var x = 260; x < 400; x++) {
          sum += px(x, (314 - (x - 206) * .4245).round()).r;
        }
        return sum / 140;
      }

      await pump(t, all.sublist(0, 51));
      final few = light(await pixels(t));
      await pump(t, all);
      await t.pump(const Duration(seconds: 1));
      expect(_stars(t).to, hasLength(5));
      final px = await pixels(t);
      expect(light(px), greaterThan(few + .1));
      // The last colour of the dust lies on top: every speck of it is there.
      final hill = svgPath(kStarsBackdrop.last.$1);
      final (rgb, _, _, points) = kMockDust.last;
      var seen = 0;
      for (var i = 0; i < points.length; i += 2) {
        final at = Offset(points[i], points[i + 1]);
        if (at.dx < 2 || at.dx > 410 || hill.contains(at + const Offset(0, 3))) continue;
        if (kConstellation.any((c) => (at - Offset(c.$1, c.$2 + 12)).distance < 50)) continue;
        expect(px(at.dx.round(), at.dy.round()), isSameColorAs(Color(0xFF000000 | rgb), threshold: .15), reason: '$at');
        seen++;
      }
      expect(seen, greaterThan(30));
    });

    testWidgets('the band is turned over the stars too, only softer', (t) async {
      await pump(t, [for (var i = 0; i < 51; i++) tent('B$i')]);
      final px = await pixels(t);
      // On the band up to the right, and as far from the middle down to the right.
      expect(px(330, 261).r, greaterThan(px(330, 367).r + .03));
    });

    testWidgets('the sky: the night of the mockup, its small stars by the hour, none over 50 buddies', (t) async {
      Future<Color Function(int, int)> at(int hour, int n) async {
        await pump(t, [for (var i = 0; i < n; i++) tent('B$i')], clock: () => DateTime(2026, 12, 29, hour));
        await t.pump(const Duration(seconds: 1));
        return pixels(t);
      }

      final night = await at(22, 5);
      expect(night(2, 0), isSameColorAs(const Color(0xFF040B12), threshold: .01));
      expect(night(2, 282), isSameColorAs(const Color(0xFF0A2430), threshold: .01));
      // One of the small stars against the sky beside it.
      double star(Color Function(int, int) px) => px(249, 191).r - px(243, 191).r;
      for (final n in [5, 15, 50]) {
        expect(star(await at(22, n)), greaterThan(.4), reason: '$n');
        expect(star(await at(18, n)), inInclusiveRange(.12, .35), reason: '$n, 45 % in the evening');
        expect(star(await at(9, n)), closeTo(0, .01), reason: '$n');
        expect(star(await at(14, n)), closeTo(0, .01), reason: '$n');
      }
      // By day the sky is Home's own.
      final morning = await at(9, 5);
      expect(morning(2, 0), isSameColorAs(SceneColors.morningSky.first, threshold: .01));
      for (final n in [51, 1200]) {
        await at(22, n);
        final sky = _painters(t).first as BuddySkyPainter;
        expect(sky.stars, isFalse, reason: '$n');
        expect(sky.shouldRepaint(const BuddySkyPainter(SceneSky.night, stars: true)), isTrue);
      }
    });

    // Bites only in the phone's renderer: flutter test --enable-impeller.
    testWidgets('nothing of the tents stays behind under the stars', (t) async {
      await loadMaterialIcons();
      await t.runAsync(loadRoboto);
      for (final n in [51, 1200]) {
        await pump(t, BuddiesPreview.madeUp(50));
        await pixels(t); // the village is really drawn first
        await pump(t, BuddiesPreview.madeUp(n));
        await t.pump(const Duration(seconds: 1));
        final px = await pixels(t);
        for (var x = 0; x < 412; x++) {
          for (var y = 472; y < 488; y++) {
            expect(px(x, y), isSameColorAs(const Color(0xFF0F332A), threshold: .01), reason: '$n: $x, $y');
          }
        }
      }
    });

    testWidgets('two on a break: each shield keeps its own halo', (t) async {
      await loadMaterialIcons();
      Future<int> dark(List<int> breaks) async {
        await pump(t, [for (var i = 0; i < 2; i++) tent('', null, breaks.contains(i))]);
        final px = await pixels(t);
        return [
          for (var x = 140; x < 176; x++)
            for (var y = 455; y < 485; y++)
              if (px(x, y).g < .12) x,
        ].length;
      }

      final none = await dark([]);
      final alone = await dark([0]);
      expect(alone, greaterThan(none + 10));
      expect(await dark([0, 1]), alone);
    });

    testWidgets('on a break among the stars: the shield under the star', (t) async {
      await loadMaterialIcons();
      Future<int> greens(bool onBreak) async {
        await pump(t, [for (var i = 0; i < 51; i++) tent('B$i', null, onBreak && i == 2)]);
        final px = await pixels(t);
        final (x, y) = kConstellation[2];
        return [
          for (var dx = -40; dx < 40; dx++)
            for (var dy = 14; dy < 34; dy++)
              if (px(x.round() + dx, y.round() + dy) case final c when c.g > .6 && c.r < .5) c,
        ].length;
      }

      expect(await greens(false), 0);
      expect(await greens(true), greaterThan(40));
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
      expect(before, hasLength(3));
      expect([for (final b in before) b.parent is RenderRepaintBoundary], everyElement(isTrue));
      final old = _painters(t);
      await pump(t, [tent('Sam', _violet), tent('Alex')]);
      final now = _painters(t);
      expect([for (var i = 0; i < 3; i++) now[i].shouldRepaint(old[i])], [false, false, true]);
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

    testWidgets('buddies come and go: every scene follows without an error', (t) async {
      for (final n in [0, 3, 15, 16, 50, 51, 500, 1200, 500, 50, 5, 6, 1, 0]) {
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
          return BuddyScene(stage: BuddyStage.few, buddies: [tent('Sam')], clock: () => now);
        }),
      ));
      final before = _painters(t);
      expect((before.first as BuddySkyPainter).sky, SceneSky.morning);
      now = DateTime(2026, 12, 29, 12, 0, 30);
      await t.pump(const Duration(minutes: 1));
      final after = _painters(t);
      expect((after.first as BuddySkyPainter).sky, SceneSky.afternoon);
      expect(after[1], same(before[1]));
      expect(after[2], same(before[2]));
      expect(builds, 1);
      // Back from the background: straight away.
      now = DateTime(2026, 12, 29, 18);
      for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      await t.pump();
      expect((_painters(t).first as BuddySkyPainter).sky, SceneSky.evening);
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
        bool preview = false,
        String first = _long,
        Map<String, TeamStreak> streaks = const {}}) async {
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
                search: BuddiesSearch(),
                row: (_, id, _) => SizedBox(height: 72, child: Text(id)),
                trailing: (_) => const [],
                emptyPanel: (_) => loading
                    ? const SizedBox.expand()
                    : ZeroBuddiesView(requests: 2, onInvite: () {}, onAddBuddies: () {}),
                onRefresh: () async {},
                loading: loading,
                friends: [
                  for (var i = 0; i < n; i++)
                    {'id': 'b$i', 'friendship_id': 'f$i', 'display_name': i == 0 ? first : 'Buddy ${10 + i}'},
                ],
                inToday: const {'b0', 'b1', 'b2', 'gone'},
                onBreak: onBreak,
                streaks: streaks,
                unread: const {},
                newest: {'f0': _night},
                ringColors: const {'b0': _violet},
                myId: _me,
                clock: () => _night,
                preview: preview,
              ),
            ),
          ),
        ),
      ));
      await t.pump(const Duration(seconds: 1));
    }

    Rect panel(WidgetTester t) => t.getRect(find.byKey(const ValueKey('panelSurface')));

    for (final size in const [Size(376, 835), Size(412, 915), Size(360, 640)]) {
      for (final n in const [0, 1, 5, 6, 15, 16, 50, 51, 500, 1200]) {
        for (final text in const [1.0, 3.0]) {
          testWidgets('$n buddies on ${size.width.toInt()} x ${size.height.toInt()}, text x$text', (t) async {
            await pump(t, n, size: size, text: text);
            expect(t.takeException(), isNull, reason: 'nothing overflows');
            final k = size.width / 412;
            final top = panel(t).top;
            expect(top, closeTo(446 * size.width / 376, .1));
            expect(size.height - top, greaterThanOrEqualTo(200));
            expect(panel(t).bottom, size.height);

            final stars = n > 50;
            final NamedPainter painter = stars ? _stars(t) : _tents(t);
            final named = n.clamp(0, 5);
            for (var i = 0; i < named; i++) {
              final name = painter.nameText(i, k);
              expect(painter.nameTops[i].dy * k + name.height, lessThan(top), reason: 'name $i clears the panel');
              expect(name.width, lessThanOrEqualTo((n < 5 ? 96 : 80) * k));
              if (i == 0) expect(name.didExceedMaxLines, isTrue, reason: '40 letters are cut');
              name.dispose();
            }
            if (n == 0) return expect(find.byType(BuddiesHeadline), findsNothing);
            final headline = t.getRect(find.byType(BuddiesHeadline));
            expect(headline.top, closeTo(t.getRect(find.byType(AppHeader)).bottom, .1));
            expect(headline.bottom, lessThanOrEqualTo((stars ? 287 : n > 15 ? 320 : 330) * k + .1),
                reason: 'clear of the scene');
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

    testWidgets('more than 15: everybody is on the scene and in the count', (t) async {
      for (final (n, stage) in [(40, BuddyStage.village), (500, BuddyStage.stars)]) {
        await pump(t, n);
        final scene = t.widget<BuddyScene>(find.byType(BuddyScene));
        expect(scene.stage, stage);
        expect(scene.buddies, hasLength(n));
        expect(find.textContaining('3 of $n are in', findRichText: true), findsOneWidget);
      }
    });

    testWidgets('a streak moves nobody but the named five', (t) async {
      List<String> names() => [for (final b in t.widget<BuddyScene>(find.byType(BuddyScene)).buddies) b.name];
      TeamStreak streak(int days) => TeamStreak(
          id: 's', teamId: 't', teamName: 'n', teamEmoji: 'x', currentStreak: days, longestStreak: days,
          lastWorkoutDate: null, isCoachMaxTeam: false, members: const [], todayCheckIns: const []);
      await pump(t, 60, streaks: {for (var i = 1; i < 5; i++) 'b$i': streak(90)});
      final before = names();
      await pump(t, 60, streaks: {for (var i = 1; i < 5; i++) 'b$i': streak(90), 'b40': streak(50), 'b9': streak(3)});
      expect(names(), before);
    });

    testWidgets('a normal build has no preview', (t) async {
      expect(kBuddiesPreview, isFalse);
      await pump(t, 5);
      expect(find.byType(BuddiesPreview), findsNothing);
      expect(find.textContaining('Preview'), findsNothing);
    });

    testWidgets('the preview: labelled, a tap goes through the numbers, the list stays', (t) async {
      final sem = t.ensureSemantics();
      await pump(t, 3, preview: true);
      expect(find.text('Preview: your real buddies'), findsOneWidget);
      expect(find.textContaining('3 of 3 are in', findRichText: true), findsOneWidget);
      for (final n in BuddiesPreview.counts.skip(1)) {
        await t.tap(find.byType(BuddiesHeadline));
        await t.pump(const Duration(seconds: 1));
        expect(find.text('Preview: made-up buddies'), findsOneWidget);
        expect(find.textContaining(' of $n are in', findRichText: true), findsOneWidget);
        expect(find.bySemanticsLabel(RegExp('^Preview: made-up buddies.*Sam is in. Alex is not in yet. Jo is on a break')),
            findsOneWidget);
        expect(find.byType(BuddiesChats), findsOneWidget);
        expect(t.takeException(), isNull);
      }
      await t.tap(find.byType(BuddiesHeadline));
      await t.pump(const Duration(seconds: 1));
      expect(find.textContaining('3 of 3 are in', findRichText: true), findsOneWidget);
      sem.dispose();
      // With no buddies at all there is still something to tap.
      await pump(t, 0, preview: true);
      expect(find.text('Preview: your real buddies'), findsOneWidget);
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
      final tents = t.widget<BuddyScene>(find.byType(BuddyScene)).buddies;
      expect([for (final x in tents) x.onBreak], [false, false, false, true, false]);
      expect([for (final x in tents) x.lit != null], [true, true, true, false, false]);
      expect(find.textContaining('3 of 5 are in', findRichText: true), findsOneWidget);
      sem.dispose();
    });

    testWidgets('loading: no tents and no number yet, rather than "no buddies"', (t) async {
      await pump(t, 0, loading: true);
      expect(t.widget<BuddyScene>(find.byType(BuddyScene)).buddies, isEmpty);
      expect(find.byType(BuddiesHeadline), findsNothing);
    });

    testWidgets('a phone on its side and a tablet: no overflow, 200 of the list left', (t) async {
      for (final size in const [Size(835, 376), Size(800, 600), Size(800, 1280)]) {
        for (final text in const [1.0, 3.0]) {
          await pump(t, 15, size: size, text: text);
          expect(t.takeException(), isNull, reason: '$size x$text');
          expect(panel(t).height, greaterThanOrEqualTo(199.9), reason: '$size x$text');
        }
      }
    });

    testWidgets('Signal Blue: the panel is midnight, a default ring stays the skin\'s own', (t) async {
      await pump(t, 5, palette: AccentPalette.signalBlue);
      final inside = t.element(find.byType(BuddiesChats));
      final c = AppColors.of(inside);
      expect((c.cardBackground, c.subtleText), (MidnightColors.card, MidnightColors.muted));
      expect(Theme.of(inside).colorScheme.onSurface, MidnightColors.text);
      expect(Theme.of(inside).colorScheme.primary, nightColors.avatarRing, reason: 'the shield on a row and on the scene');
      expect(c.avatarRing, AccentPalette.signalBlue.avatarRing);
      expect([for (final x in t.widget<BuddyScene>(find.byType(BuddyScene)).buddies) x.lit],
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
      expect([for (final x in scene.buddies) x.name], ['Lee', 'Alex', 'Sam', 'Max', 'Kim', 'Jo']);
      expect([for (final x in scene.buddies) x.lit],
          [AccentPalette.emeraldInk.avatarRing, null, _violet, null, null, null]);
      expect([for (final x in scene.buddies) if (x.onBreak) x.name], ['Alex']);
      expect(find.textContaining('2 of 6 are in', findRichText: true), findsOneWidget, reason: 'no Coach Max');
    });
  });
}
