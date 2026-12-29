import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/pages/shop/fitting_room_page.dart';
import 'package:gym_buddy_app/pages/shop/purchase_animation.dart';
import 'package:gym_buddy_app/pages/shop/shop_scene.dart';
import 'package:gym_buddy_app/pages/shop/shop_shelf.dart';
import 'package:gym_buddy_app/pages/shop_page.dart';
import 'package:gym_buddy_app/services/coin_service.dart';
import 'package:gym_buddy_app/services/saved_copy.dart';
import 'package:gym_buddy_app/services/shop_picks.dart';
import 'package:gym_buddy_app/services/tab_refresh.dart';
import 'package:gym_buddy_app/theme/accent_theme_provider.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/utils/hex_color.dart';
import 'package:gym_buddy_app/widgets/app_header.dart';
import 'package:gym_buddy_app/widgets/avatars/animated_coach_max.dart';
import 'package:gym_buddy_app/widgets/header_motion.dart';
import 'package:gym_buddy_app/widgets/user_avatar.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_supabase_instance.dart';
import 'support/shop_items.dart';

const _me = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';

const _themes = {
  'emerald': AccentPalette.emeraldInk,
  'blue': AccentPalette.signalBlue,
  'lime': AccentPalette.limeSpark,
};

/// The server's side of the Shop.
class _Server {
  int coins = 1000;
  int level = 20;
  Set<String> owned = {'owned_ring'};
  bool refuse = false;
  Completer<void>? hold;
  int purchases = 0;

  Object? reply(http.Request r) {
    switch (r.url.pathSegments.last) {
      case 'get_my_profile':
        return {'coin_balance': coins, 'level': level, 'xp': 0};
      case 'level_definitions':
        return {'xp_required': 0, 'title': 'T'};
      case 'shop_items':
        return [
          for (final i in shopCatalogue())
            {
              'id': i.id,
              'name': i.name,
              'category': i.category,
              'cost': i.cost,
              'emoji': i.emoji,
              'asset_id': i.assetId,
              'unlock_level': i.unlockLevel,
              'color_hex': i.colorHex,
              'unlock_achievement_id': i.unlockAchievementId,
              'unlock_path': i.unlockPath,
            },
        ];
      case 'user_inventory':
        return [for (final id in owned) {'shop_item_id': id, 'equipped': false}];
      case 'purchase_shop_item':
        purchases++;
        return _purchase(RegExp(r'"p_shop_item_id":"(\w+)"').firstMatch(r.body)!.group(1)!);
      case 'equip_shop_item':
        return true;
      default:
        return [];
    }
  }

  Future<Object?> _purchase(String id) async {
    await hold?.future;
    if (refuse) return {'success': false, 'reason': 'insufficient_funds'};
    owned.add(id);
    coins -= shopCatalogue().firstWhere((i) => i.id == id).cost;
    return {'success': true, 'new_balance': coins};
  }
}

void main() {
  setUpAll(() => FakeSupabaseInstance.init(_me));

  late _Server server;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    server = _Server();
    FakeSupabaseInstance.reply = server.reply;
    FakeSupabaseInstance.calls.clear();
    shownTab.value = null;
    ShopPage.opened = false;
  });

  Widget app(Widget home,
          {AccentPalette palette = AccentPalette.emeraldInk, bool reduce = false, double scale = 1}) =>
      ChangeNotifierProvider(
        create: (_) => AccentThemeProvider(),
        child: MaterialApp(
          theme: AppTheme.fromAccent(palette),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(disableAnimations: reduce, textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: home,
        ),
      );

  void phone(WidgetTester t, [Size size = const Size(360, 640)]) {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
  }

  /// Lets real futures (HTTP, prefs) land between frames.
  Future<void> settle(WidgetTester t, [int n = 6]) async {
    for (var i = 0; i < n; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump(const Duration(milliseconds: 10));
    }
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  }

  final shelfMedal = find.descendant(of: find.byType(ShopShelf), matching: find.byType(ShopPreview));

  group('shop home', () {
    testWidgets('shows the rare, both shelves, Max and the countdown, and nothing else', (t) async {
      phone(t);
      await t.pumpWidget(app(ShopPage(now: () => DateTime(2026, 12, 23, 18, 47))));
      await settle(t);
      await t.pump(const Duration(seconds: 2));
      expect(find.text("This week's rare"), findsOneWidget);
      expect(find.text('5 days left'), findsOneWidget);
      expect(find.text('AVATARS'), findsOneWidget);
      expect(find.text('RINGS'), findsOneWidget);
      expect(shelfMedal, findsNWidgets(6));
      expect(find.text('Fresh picks today!'), findsOneWidget);
      expect(find.text('Coach Max · AI'), findsOneWidget);
      expect(find.text('New picks in 5 h 13 m'), findsOneWidget);
      expect(find.byType(TabBar), findsNothing);
      for (final gone in ['Frame', 'Badge', 'Streak', 'Shark', 'Eagle', 'Mystery']) {
        expect(find.text(gone), findsNothing);
      }
      await close(t);
    });

    testWidgets('every medal and the rare read out name, price and owned', (t) async {
      final handle = t.ensureSemantics();
      phone(t);
      final now = DateTime(2026, 12, 23, 12);
      final picks = shopPicks(items: shopCatalogue(), level: 20, uid: _me, now: now);
      await t.runAsync(() => picks.save(_me));
      server.owned.add(picks.rings.first);
      await t.pumpWidget(app(ShopPage(now: () => now)));
      await settle(t);
      await t.pump(const Duration(seconds: 2));
      final byId = {for (final i in shopCatalogue()) i.id: i};
      for (final id in [...picks.avatars, ...picks.rings]) {
        final i = byId[id]!;
        final label = '${i.name}, ${i.cost} coins${id == picks.rings.first ? ', owned' : ''}';
        expect(find.bySemanticsLabel(label), findsOneWidget);
        final size = t.getSemantics(find.bySemanticsLabel(label)).rect.size;
        expect(size.width >= 48 && size.height >= 48, isTrue);
      }
      final rare = byId[picks.weekly]!;
      expect(
          find.bySemanticsLabel(
              "This week's rare, ${rare.name}, ${rare.cost} coins, 5 days left"),
          findsOneWidget);
      expect(find.text('Owned'), findsOneWidget);
      handle.dispose();
      await close(t);
    });

    testWidgets('a level 1 user is told when avatars start, not that they have them all', (t) async {
      phone(t);
      server.level = 1;
      await t.pumpWidget(app(const ShopPage()));
      await settle(t);
      expect(find.text('More at level 3'), findsOneWidget);
      expect(find.text('You have them all'), findsNothing);
      await close(t);
    });

    testWidgets('no eligible rare hides the card', (t) async {
      phone(t);
      server.level = 1;
      server.owned.addAll({'mint', 'ocean'});
      await t.pumpWidget(app(const ShopPage()));
      await settle(t);
      expect(find.byType(RareCard), findsNothing);
      expect(shelfMedal, findsNWidgets(2));
      await close(t);
    });

    testWidgets('a failed load offers a retry', (t) async {
      phone(t);
      FakeSupabaseInstance.reply = (_) => http.Response('{"message":"no"}', 400);
      await t.pumpWidget(app(const ShopPage()));
      await settle(t);
      expect(find.text('Could not load the Shop'), findsOneWidget);
      FakeSupabaseInstance.reply = server.reply;
      await t.tap(find.text('Try again'));
      await settle(t);
      expect(shelfMedal, findsNWidgets(6));
      await close(t);
    });

    testWidgets('saved picks without a catalogue are a retry, not bought-out shelves', (t) async {
      phone(t);
      final picks = shopPicks(items: shopCatalogue(), level: 20, uid: _me, now: DateTime.now());
      await t.runAsync(() => picks.save(_me));
      FakeSupabaseInstance.reply = (_) => http.Response('{"message":"no"}', 400);
      await t.pumpWidget(app(const ShopPage()));
      await settle(t);
      expect(find.text('Could not load the Shop'), findsOneWidget);
      expect(find.text('You have them all'), findsNothing);
      await close(t);
    });

    testWidgets('an unknown level is a retry, never a level 1 shop', (t) async {
      phone(t);
      FakeSupabaseInstance.reply = (r) => r.url.pathSegments.last == 'level_definitions'
          ? http.Response('{"message":"no"}', 400)
          : server.reply(r);
      await t.pumpWidget(app(const ShopPage()));
      await settle(t);
      expect(find.text('Could not load the Shop'), findsOneWidget);
      expect(find.text('More at level 3'), findsNothing);
      await close(t);
    });

    testWidgets('the picks change at midnight while the page is open', (t) async {
      phone(t);
      var now = DateTime(2026, 12, 27, 23, 59, 30); // Sunday: the rare changes too
      await t.pumpWidget(app(ShopPage(now: () => now)));
      await settle(t);
      expect(find.text('Last day'), findsOneWidget);
      now = DateTime(2026, 12, 28, 0, 0, 1);
      await t.pump(const Duration(seconds: 32));
      await t.pump();
      expect(find.text('7 days left'), findsOneWidget);
      expect(find.text('New picks in 24 h 0 m'), findsOneWidget);
      await close(t);
    });

    for (final MapEntry(key: name, value: palette) in _themes.entries) {
      for (final scale in [1.0, 2.0, 3.1]) {
        testWidgets('fits 360 dp in $name at text size $scale, with no sideways scroll', (t) async {
          phone(t);
          await t.pumpWidget(app(const ShopPage(), palette: palette, scale: scale));
          await settle(t);
          await t.pump(const Duration(seconds: 2));
          expect(t.takeException(), isNull);
          expect(
              t
                  .widgetList<Scrollable>(find.byType(Scrollable))
                  .every((s) => s.axisDirection == AxisDirection.down),
              isTrue);
          await t.drag(find.byType(SingleChildScrollView), const Offset(0, -900));
          await t.pump(const Duration(seconds: 1));
          expect(t.takeException(), isNull);
          await close(t);
        });
      }
    }
  });

  group('medal motion', () {
    /// How far medal [i] is from dropped in: 1 is in place.
    double opacity(WidgetTester t, [int i = 5]) => t
        .widget<Opacity>(
            find.ancestor(of: shelfMedal.at(i), matching: find.byType(Opacity)).first)
        .opacity;

    /// The transforms around medal [i]'s disc, from the inside: spin, sway.
    Matrix4 spin(WidgetTester t, Finder disc) => t
        .widgetList<Transform>(find.ancestor(of: disc, matching: find.byType(Transform)))
        .first
        .transform;
    double tilt(WidgetTester t, int i) => t
        .widgetList<Transform>(
            find.ancestor(of: shelfMedal.at(i), matching: find.byType(Transform)))
        .elementAt(1)
        .transform
        .entry(1, 0);
    List<String> onShow(WidgetTester t) =>
        [for (final m in t.widgetList<ShopPreview>(shelfMedal)) m.item.id];
    final rareDisc = find.descendant(of: find.byType(RareCard), matching: find.byType(ShopPreview));
    String rare(WidgetTester t) => t.widget<ShopPreview>(rareDisc).item.id;

    ShopPicks picksOn(DateTime now) =>
        shopPicks(items: shopCatalogue(), level: 20, uid: _me, now: now);
    List<String> ids(ShopPicks p) => [...p.avatars, ...p.rings];

    /// Follows a running spin to its end. Every medal goes from [from] to [to]
    /// left to right, is never drawn mirrored and never drops.
    Future<void> followSpin(WidgetTester t, List<String> from, List<String> to,
        {VoidCallback? onFrame}) async {
      // An item picked for the same place on both days tells nothing.
      final moves = [for (var i = 0; i < 6; i++) if (from[i] != to[i]) i];
      expect(moves.length, greaterThan(2));
      var last = 0;
      var edges = 0;
      for (var ms = 0; ms < 2400; ms += 20) {
        final now = onShow(t);
        final changed = moves.where((i) => now[i] == to[i]).length;
        for (final (n, i) in moves.indexed) {
          expect(now[i], n < changed ? to[i] : from[i], reason: 'left to right');
        }
        expect(changed - last, inInclusiveRange(0, 1));
        last = changed;
        for (var i = 0; i < 6; i++) {
          final width = spin(t, shelfMedal.at(i)).entry(0, 0);
          expect(width, greaterThanOrEqualTo(-1e-9), reason: 'mirrored');
          if (width < 0.3) edges++;
          expect(opacity(t, i), 1);
        }
        onFrame?.call();
        await t.pump(const Duration(milliseconds: 20));
      }
      expect(last, moves.length);
      expect(onShow(t), to);
      expect(edges, greaterThan(6), reason: 'they did turn');
      expect(spin(t, shelfMedal.at(5)).entry(0, 0), 1);
    }

    test('drop, spin or neither', () {
      ShopPicks on(String day) => ShopPicks(day: day, week: '2026-12-21');
      final today = on('2026-12-23'), yesterday = on('2026-12-22');
      MedalMotion move(ShopPicks? shown, {bool opened = false, bool reduced = false}) =>
          medalMotion(shown: shown, next: today, opened: opened, reduced: reduced);
      expect(move(null), MedalMotion.drop);
      expect(move(today), MedalMotion.drop, reason: 'launched again on the same day');
      expect(move(today, opened: true), MedalMotion.none);
      expect(move(yesterday, opened: true), MedalMotion.spin);
      expect(move(yesterday), MedalMotion.spin, reason: 'the spin wins');
      for (final shown in [null, today, yesterday]) {
        expect(move(shown, reduced: true), MedalMotion.none);
      }
    });

    test('a spin is one full turn, new from edge-on, never mirrored', () {
      for (var i = 0; i < 6; i++) {
        expect(medalSpin(0, i), (turn: 0.0, changed: false));
        expect(medalSpin(1, i).turn, closeTo(0, 1e-9));
        expect(medalSpin(1, i).changed, isTrue);
        var edges = 0;
        var before = medalSpin(0, i);
        for (var k = 1; k <= 2200; k++) {
          final now = medalSpin(k / 2200, i);
          expect(now.turn.abs(), lessThanOrEqualTo(math.pi / 2 + 1e-9));
          if (now.turn < before.turn - 1) edges++; // from edge-on to edge-on
          if (now.changed && !before.changed) {
            expect(now.turn.abs(), closeTo(math.pi / 2, 0.05));
            expect(edges, lessThanOrEqualTo(1));
          }
          before = now;
        }
        expect(edges, 2, reason: 'edge-on twice is one full turn');
      }
    });

    test('the sway is 2.5 degrees at most, and out of step', () {
      const most = 2.5 * math.pi / 180;
      for (var k = 0; k < 100; k++) {
        expect(medalSway(k / 100, 2).abs(), lessThanOrEqualTo(most));
      }
      expect(medalSway(0, 1), isNot(closeTo(medalSway(0, 2), 0.001)));
      expect(medalSway(1, 3), closeTo(medalSway(0, 3), 1e-9), reason: 'the loop has no seam');
    });

    testWidgets('the first visit after a launch drops; later ones only sway', (t) async {
      phone(t);
      shownTab.value = AppTab.shop;
      await t.pumpWidget(app(const ShopPage()));
      await settle(t);
      expect(opacity(t), lessThan(1));
      await t.pump(const Duration(seconds: 2));
      expect(opacity(t), 1);

      for (var visit = 0; visit < 2; visit++) {
        shownTab.value = AppTab.dashboard;
        await t.pump();
        final left = tilt(t, 0);
        await t.pump(const Duration(milliseconds: 900));
        expect(tilt(t, 0), left, reason: 'still while another tab shows');
        shownTab.value = AppTab.shop;
        await t.pump();
        for (var i = 0; i < 10; i++) {
          expect(opacity(t), 1);
          expect(spin(t, shelfMedal.at(0)).entry(0, 0), 1);
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(tilt(t, 0), isNot(left));
        expect(tilt(t, 0), isNot(closeTo(tilt(t, 1), 1e-4)));
        expect(tilt(t, 0).abs(), lessThan(math.sin(2.51 * math.pi / 180)));
      }

      // Signed out and in again: a new page, but not a new launch.
      await close(t);
      await t.pumpWidget(app(const ShopPage()));
      await settle(t);
      expect(opacity(t), 1);
      await close(t);
    });

    testWidgets('a nav tap that only crosses the Shop does not use up the drop', (t) async {
      phone(t);
      shownTab.value = AppTab.shop;
      await t.pumpWidget(app(const ShopPage()));
      await settle(t);
      await t.pump(const Duration(milliseconds: 100));
      shownTab.value = AppTab.profile;
      await t.pump(const Duration(seconds: 3));
      expect(opacity(t), 0);
      shownTab.value = AppTab.shop;
      await t.pump();
      await t.pump(const Duration(milliseconds: 60));
      expect(opacity(t, 0), inExclusiveRange(0, 1));
      await t.pump(const Duration(seconds: 2));
      expect(opacity(t), 1);
      await close(t);
    });

    testWidgets('the sway stops behind a fitting room and in the background', (t) async {
      phone(t);
      await t.pumpWidget(app(const ShopPage()));
      await settle(t);
      await t.pump(const Duration(seconds: 2));
      for (final s in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      await t.pump(); // the last frame asked for before it went
      expect(t.binding.hasScheduledFrame, isFalse);
      for (final s in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        t.binding.handleAppLifecycleStateChanged(s);
      }
      await t.pump();
      final back = tilt(t, 0);
      await t.pump(const Duration(milliseconds: 300));
      expect(tilt(t, 0), isNot(back));

      await t.tap(rareDisc);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      double hidden() => t
          .widgetList<Transform>(find.ancestor(
              of: find.byType(ShopPreview, skipOffstage: false).at(1),
              matching: find.byType(Transform, skipOffstage: false)))
          .elementAt(1)
          .transform
          .entry(1, 0);
      final covered = hidden();
      await t.pump(const Duration(milliseconds: 700));
      expect(hidden(), covered);
      await close(t);
    });

    testWidgets('midnight with the Shop open: a spin, and the rare stays in its week', (t) async {
      phone(t);
      var now = DateTime(2026, 12, 23, 23, 59, 30); // Wednesday
      final old = picksOn(now);
      await t.pumpWidget(app(ShopPage(now: () => now)));
      await settle(t);
      await t.pump(const Duration(seconds: 2));
      expect(onShow(t), ids(old));
      now = DateTime(2026, 12, 24, 0, 0, 1);
      final next = shopPicks(items: shopCatalogue(), level: 20, uid: _me, now: now, saved: old);
      expect(ids(next), isNot(ids(old)));
      await t.pump(const Duration(seconds: 30));
      await t.pump();
      await followSpin(t, ids(old), ids(next), onFrame: () {
        expect(spin(t, rareDisc).entry(0, 0), 1, reason: 'the rare is still this week\'s');
        expect(rare(t), old.weekly);
      });
      // The next visit: neither.
      shownTab.value = AppTab.dashboard;
      await t.pump();
      shownTab.value = AppTab.shop;
      await t.pump(const Duration(milliseconds: 200));
      expect(opacity(t), 1);
      expect(spin(t, shelfMedal.at(0)).entry(0, 0), 1);
      await close(t);
    });

    testWidgets('a new week turns the rare as well', (t) async {
      phone(t);
      var now = DateTime(2026, 12, 27, 23, 59, 30); // Sunday
      await t.pumpWidget(app(ShopPage(now: () => now)));
      await settle(t);
      await t.pump(const Duration(seconds: 2));
      final old = rare(t);
      now = DateTime(2026, 12, 28, 0, 0, 1);
      final next = shopPicks(
          items: shopCatalogue(), level: 20, uid: _me, now: now, saved: picksOn(DateTime(2026, 12, 27)));
      expect(next.weekly, isNot(old), reason: 'or this test shows nothing');
      await t.pump(const Duration(seconds: 30));
      await t.pump();
      expect(rare(t), old);
      var narrowest = 1.0;
      for (var ms = 0; ms < 800; ms += 20) {
        final width = spin(t, rareDisc).entry(0, 0);
        expect(width, greaterThanOrEqualTo(-1e-9));
        // Old until it has been edge-on.
        if (rare(t) == old) expect(narrowest, greaterThan(0));
        narrowest = math.min(narrowest, width);
        await t.pump(const Duration(milliseconds: 20));
      }
      expect(narrowest, lessThan(0.3));
      expect(rare(t), next.weekly);
      expect(spin(t, rareDisc).entry(0, 0), 1);
      await close(t);
    });

    for (final days in [1, 12]) {
      testWidgets('launched $days days later: the spin wins over the drop', (t) async {
        phone(t);
        final now = DateTime(2026, 12, 23, 12);
        final old = picksOn(DateTime(2026, 12, 23 - days, 12));
        await t.runAsync(() => SavedCopy.write(_me, 'shop_picks', old.toSaved(),
            now: DateTime.now().subtract(Duration(days: days))));
        final next = shopPicks(items: shopCatalogue(), level: 20, uid: _me, now: now, saved: old);
        shownTab.value = AppTab.shop;
        await t.pumpWidget(app(ShopPage(now: () => now)));
        for (var i = 0; i < 40 && shelfMedal.evaluate().isEmpty; i++) {
          await settle(t, 1);
        }
        await followSpin(t, ids(old), ids(next));
        // And the drop is not still owed.
        shownTab.value = AppTab.dashboard;
        await t.pump();
        shownTab.value = AppTab.shop;
        await t.pump(const Duration(milliseconds: 100));
        expect(opacity(t), 1);
        await close(t);
      });
    }

    testWidgets('a slow first load: the spin waits for the shelves, not behind the spinner', (t) async {
      phone(t);
      final now = DateTime(2026, 12, 23, 12);
      final old = picksOn(DateTime(2026, 12, 22, 12));
      await t.runAsync(() async {
        await old.save(_me);
        await SavedCopy.write(
            _me, 'shop', shopSavedPayload(items: shopCatalogue(), balance: 1000, level: 20)!);
      });
      final hold = Completer<void>();
      FakeSupabaseInstance.reply = (r) => r.url.pathSegments.last == 'shop_items'
          ? hold.future.then((_) => server.reply(r))
          : server.reply(r);
      // A swipe builds the page before it becomes the tab on screen.
      shownTab.value = AppTab.dashboard;
      await t.pumpWidget(app(ShopPage(now: () => now)));
      await settle(t);
      shownTab.value = AppTab.shop;
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 3));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      hold.complete();
      for (var i = 0; i < 40 && shelfMedal.evaluate().isEmpty; i++) {
        await settle(t, 1);
      }
      await followSpin(t, ids(old), ids(shopPicks(
          items: shopCatalogue(), level: 20, uid: _me, now: now, saved: old)));
      await close(t);
    });

    testWidgets('reduced motion: in place at once, still, and new picks just change', (t) async {
      phone(t);
      var now = DateTime(2026, 12, 27, 23, 59, 30);
      final old = picksOn(now);
      await t.pumpWidget(app(ShopPage(now: () => now), reduce: true));
      await settle(t);
      void still() {
        for (var i = 0; i < 6; i++) {
          expect(opacity(t, i), 1);
          expect(tilt(t, i), 0);
          expect(spin(t, shelfMedal.at(i)).entry(0, 0), 1);
        }
        expect(spin(t, rareDisc).entry(0, 0), 1);
      }

      still();
      expect(t.binding.hasScheduledFrame, isFalse, reason: 'nothing loops');
      now = DateTime(2026, 12, 28, 0, 0, 1);
      final next = shopPicks(items: shopCatalogue(), level: 20, uid: _me, now: now, saved: old);
      await t.pump(const Duration(seconds: 32));
      await t.pump();
      expect(onShow(t), ids(next));
      expect(rare(t), next.weekly);
      still();
      await close(t);
    });

    testWidgets('reduced motion switched on in the middle of the drop ends it', (t) async {
      phone(t);
      await t.pumpWidget(app(const ShopPage()));
      await settle(t);
      expect(opacity(t), lessThan(1));
      await t.pumpWidget(app(const ShopPage(), reduce: true));
      await t.pump();
      expect(opacity(t), 1);
      expect(tilt(t, 5), 0);
      expect(t.takeException(), isNull);
      await close(t);
    });
  });

  group('buying, through the real page', () {
    /// Opens the first ring on the shelf and returns it.
    Future<ShopItem> openRing(WidgetTester t, {bool reduce = false}) async {
      phone(t, const Size(400, 900));
      await t.pumpWidget(app(const ShopPage(), reduce: reduce));
      await settle(t);
      await t.pump(const Duration(seconds: 2));
      final medal = find.descendant(
          of: find.widgetWithText(ShopShelf, 'RINGS'), matching: find.byType(ShopPreview));
      final item = t.widget<ShopPreview>(medal.first).item;
      await t.ensureVisible(medal.first);
      await t.pump();
      await t.tap(medal.first);
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      expect(find.byType(FittingRoomPage), findsOneWidget);
      return item;
    }

    PurchaseOverlay overlay(WidgetTester t) => t.widget(find.byType(PurchaseOverlay));
    double seconds(WidgetTester t) =>
        overlay(t).clock.value * kPurchaseDuration.inMilliseconds / 1000;

    /// The one who has taken over, else the one in the row.
    AnimatedCoachMax max(WidgetTester t) => t
        .widgetList<AnimatedCoachMax>(find.descendant(
            of: find.byType(FittingRoomPage), matching: find.byType(AnimatedCoachMax)))
        .last;

    /// Nobody has been knocked away and nobody has landed.
    void expectAtRest(WidgetTester t, ShopItem item) {
      expect(find.byType(Knocked), findsNWidgets(5));
      for (final k in t.widgetList<Knocked>(find.byType(Knocked))) {
        expect(k.s, 0, reason: '${k.by}');
      }
      expect(max(t).size, 46);
      expect(max(t).shop, CoachMaxShop.keeper);
      expect(find.text('Yours! Put it on'), findsNothing);
    }

    /// What Coach Max leaves: himself, his bubble, the new balance and the
    /// button, with everything he knocked away gone.
    void expectTakenOver(WidgetTester t, ShopItem item) {
      expect(overlay(t).clock.value, 1);
      expect(find.text('${1000 - item.cost}'), findsOneWidget);
      expect(find.text('Ka-ching! Pleasure doing business.'), findsOneWidget);
      expect(max(t).size, kMaxLanded);
      expect(max(t).shop, CoachMaxShop.cash);
      expect(find.byType(Knocked), findsNWidgets(5));
      for (final k in find.byType(Knocked).evaluate()) {
        final o = find.descendant(of: find.byWidget(k.widget), matching: find.byType(Opacity));
        expect(t.widget<Opacity>(o.first).opacity, 0, reason: '${(k.widget as Knocked).by}');
      }
      final button = find.widgetWithText(ElevatedButton, 'Yours! Put it on');
      expect(t.widget<ElevatedButton>(button).enabled, isTrue);
    }

    testWidgets('only the button moves until the server answers; then it all plays out', (t) async {
      final item = await openRing(t);
      server.hold = Completer();
      await t.tap(find.text('Buy · ${item.cost} coins'));
      await settle(t);
      expect(server.purchases, 1);
      expect(find.text('Paying…'), findsOneWidget);
      // A second tap while the first is on its way buys nothing.
      await t.tap(find.text('Paying…'));
      await settle(t);
      expect(server.purchases, 1);
      // A slow server: the press is held, and nothing else has begun.
      await t.pump(const Duration(seconds: 2));
      expect(seconds(t), closeTo(kPurchasePress, 1e-3));
      expectAtRest(t, item);
      expect(find.text('1000'), findsOneWidget);

      server.hold!.complete();
      await settle(t, 3);
      expect(max(t).shop, CoachMaxShop.determined);
      expect(seconds(t), inExclusiveRange(kPurchasePress, 0.5), reason: 'on from the press');
      Future<void> until(double s) =>
          t.pump(Duration(milliseconds: ((s - seconds(t)) * 1000).round()));
      await until(2.2);
      expect(max(t).shop, CoachMaxShop.keeper, reason: 'he has landed');
      expect(find.text('1000'), findsOneWidget, reason: 'the balance waits for the coins');
      await until(3.2);
      expect(find.text('1000'), findsNothing);
      expect(find.text('${1000 - item.cost}'), findsNothing, reason: 'still running down');
      await until(4.4);
      expect(max(t).shop, CoachMaxShop.cash);
      expect(find.text('${1000 - item.cost}'), findsOneWidget);
      expect(find.text('Ka-ching! Pleasure doing business.'), findsNothing);
      await until(5.0);
      expect(find.text('Ka-ching! Pleasure doing business.'), findsOneWidget);
      expect(find.text('Yours! Put it on'), findsNothing);
      await until(5.8);
      await t.pump();
      expectTakenOver(t, item);
      await close(t);
    });

    testWidgets('a refused purchase plays nothing and says so', (t) async {
      final item = await openRing(t);
      server.refuse = true;
      await t.tap(find.text('Buy · ${item.cost} coins'));
      await settle(t);
      expect(find.text('Purchase failed. Try again.'), findsOneWidget);
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 500));
        expect(overlay(t).clock.value, 0);
        expect(find.text('1000'), findsOneWidget);
        expectAtRest(t, item);
      }
      expect(find.text('Buy · ${item.cost} coins'), findsOneWidget, reason: 'it can be tried again');
      await close(t);
    });

    testWidgets('a dropped connection plays nothing either', (t) async {
      final item = await openRing(t);
      FakeSupabaseInstance.reply = (r) => r.url.pathSegments.last == 'purchase_shop_item'
          ? http.Response('{"message":"down"}', 500)
          : server.reply(r);
      await t.tap(find.text('Buy · ${item.cost} coins'));
      await settle(t);
      expect(find.text('Purchase failed. Try again.'), findsOneWidget);
      expect(overlay(t).clock.value, 0);
      expectAtRest(t, item);
      await close(t);
    });

    testWidgets('a tap anywhere skips to the end', (t) async {
      final item = await openRing(t);
      await t.tap(find.text('Buy · ${item.cost} coins'));
      await settle(t);
      expect(overlay(t).clock.value, inExclusiveRange(0, 1));
      // Where the new button will be, which this tap must not press.
      await t.tapAt(const Offset(200, 840));
      await t.pump();
      expectTakenOver(t, item);
      await settle(t);
      expect(FakeSupabaseInstance.targets, isNot(contains('equip_shop_item')));
      await close(t);
    });

    for (final ms in [100, 1000, 3000, 5000]) {
      testWidgets('Back leaves at once $ms ms into it, and the shelf says Owned', (t) async {
        final item = await openRing(t);
        await t.tap(find.text('Buy · ${item.cost} coins'));
        await settle(t);
        await t.pump(Duration(milliseconds: ms));
        expect(overlay(t).clock.value, inExclusiveRange(0, 1));
        await t.tap(find.byType(BackButton));
        await t.pump();
        await t.pump(const Duration(seconds: 1));
        expect(find.byType(FittingRoomPage), findsNothing);
        expect(t.takeException(), isNull);
        expect(find.text('Owned'), findsOneWidget);
        expect(shelfMedal, findsNWidgets(6), reason: 'it keeps its place today');
        await close(t);
      });
    }

    testWidgets('leaving while the server is still deciding is fine', (t) async {
      final item = await openRing(t);
      server.hold = Completer();
      await t.tap(find.text('Buy · ${item.cost} coins'));
      await settle(t);
      await t.tap(find.byType(BackButton));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      server.hold!.complete();
      await settle(t);
      expect(t.takeException(), isNull);
      expect(find.text('Owned'), findsOneWidget);
      await close(t);
    });

    testWidgets('reduced motion jumps to the end state', (t) async {
      final item = await openRing(t, reduce: true);
      await t.tap(find.text('Buy · ${item.cost} coins'));
      await settle(t);
      expectTakenOver(t, item);
      await t.pump(const Duration(seconds: 1));
      expect(t.binding.hasScheduledFrame, isFalse, reason: 'nothing loops');
      await close(t);
    });

    testWidgets('Put it on equips the ring and the button says so', (t) async {
      final item = await openRing(t, reduce: true);
      await t.tap(find.text('Buy · ${item.cost} coins'));
      await settle(t);
      await t.tap(find.text('Yours! Put it on'));
      await settle(t);
      expect(FakeSupabaseInstance.targets, contains('equip_shop_item'));
      expect(find.text("You're wearing it"), findsOneWidget);
      await close(t);
    });

    testWidgets('an avatar put on is saved by its app id and shows in the header at once', (t) async {
      phone(t, const Size(400, 900));
      final motion = HeaderMotion(const TestVSync());
      final worn = ValueNotifier<String?>('bear');
      // The shell reads the profile again; here it reads what was written.
      String? written;
      FakeSupabaseInstance.reply = (r) {
        if (r.method == 'PATCH') {
          written = (jsonDecode(r.body) as Map)['avatar_id'] as String;
        }
        return server.reply(r);
      };
      await t.pumpWidget(app(
        AppHeaderScope(
          motion: motion,
          avatarId: worn,
          onAvatarTap: () {},
          onCoinsTap: () {},
          onAvatarChanged: () => worn.value = written,
          child: const ShopPage(),
        ),
        reduce: true,
      ));
      await settle(t);
      final medal = find.descendant(
          of: find.widgetWithText(ShopShelf, 'AVATARS'), matching: find.byType(ShopPreview));
      final item = t.widget<ShopPreview>(medal.first).item;
      await t.ensureVisible(medal.first);
      await t.pump();
      await t.tap(medal.first);
      await t.pump();
      await t.pump(const Duration(milliseconds: 600));
      await t.tap(find.text('Buy · ${item.cost} coins'));
      await settle(t);
      await t.tap(find.text('Yours! Put it on'));
      await settle(t);
      expect(written, item.assetId.substring('avatar_'.length));
      expect(find.text("You're wearing it"), findsOneWidget);
      await t.tap(find.byType(BackButton));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      final header = find.descendant(of: find.byType(AppHeader), matching: find.byType(UserAvatar));
      expect(t.widget<UserAvatar>(header).avatarId, written);
      await close(t);
      motion.dispose();
      worn.dispose();
    });

    testWidgets('too few coins: disabled, flat eyes, and no purchase is sent', (t) async {
      server.coins = 100;
      final item = await openRing(t);
      final short = item.cost - 100;
      expect(find.text('$short coins short'), findsOneWidget);
      expect(find.text('$short short. It is worth training for.'), findsOneWidget);
      expect(max(t).shop, CoachMaxShop.short);
      expect(t.widget<ElevatedButton>(find.byType(ElevatedButton)).enabled, isFalse);
      await t.tap(find.text('$short coins short'));
      await settle(t);
      expect(server.purchases, 0);
      await close(t);
    });
  });

  group('fitting room layout', () {
    for (final MapEntry(key: name, value: palette) in _themes.entries) {
      for (final scale in [1.0, 2.0, 3.1]) {
        testWidgets('fits 360 x 640 in $name at text size $scale, buying and done', (t) async {
          phone(t);
          final data = ValueNotifier<ShopData>((items: shopCatalogue(), coins: 1000, level: 20));
          await t.pumpWidget(app(
            FittingRoomPage(
              itemId: 'sunflower',
              data: data,
              avatarId: ValueNotifier('bear'),
              onBuy: (i) async {
                data.value = (items: shopCatalogue(owned: {'sunflower'}), coins: 600, level: 20);
                return true;
              },
              onWear: (_) async => false,
            ),
            palette: palette,
            scale: scale,
          ));
          await t.tap(find.byType(ElevatedButton));
          for (var i = 0; i < 65; i++) {
            await t.pump(const Duration(milliseconds: 100));
            expect(t.takeException(), isNull);
          }
          expect(find.text('600'), findsOneWidget);
          final button = t.getRect(find.widgetWithText(ElevatedButton, 'Yours! Put it on'));
          expect(button.height, greaterThanOrEqualTo(48));
          expect(button.bottom, lessThanOrEqualTo(640));
          // Coach Max stands clear of the button and of his bubble.
          final max = t.getRect(find.byType(AnimatedCoachMax).last);
          expect(max.bottom, lessThanOrEqualTo(button.top + 5));
          expect(t.getRect(find.byType(ShopBubble).last).bottom, lessThanOrEqualTo(max.top + 1));
          expect(t.getSize(find.byType(BackButton)).shortestSide, greaterThanOrEqualTo(48));
          await t.tap(find.text('Yours! Put it on'));
          await t.pump();
          await t.pump(const Duration(seconds: 1));
          expect(find.text('Could not put it on. Try again.'), findsOneWidget);
          await close(t);
        });
      }
    }

    testWidgets('a ring is tried on around the avatar worn now; an avatar is itself', (t) async {
      final data = ValueNotifier<ShopData>((items: shopCatalogue(), coins: 1000, level: 20));
      Widget room(String id) => FittingRoomPage(
            key: ValueKey(id),
            itemId: id,
            data: data,
            avatarId: ValueNotifier('wolf'),
            onBuy: (_) async => null,
            onWear: (_) async => true,
          );
      await t.pumpWidget(app(room('mint')));
      expect(t.widget<UserAvatar>(find.byType(UserAvatar)).avatarId, 'wolf');
      await t.pumpWidget(app(room('unicorn')));
      await t.pump(const Duration(seconds: 1));
      expect(t.widget<UserAvatar>(find.byType(UserAvatar)).avatarId, 'unicorn');
      expect(find.text('🦄'), findsOneWidget);
      await close(t);
    });
  });

  test('the purchase runs in order and everything is at rest at the end', () {
    // The button, and nothing else before the server can have answered.
    expect(purchaseAt(0.15).press, 1);
    expect(purchaseAt(1.2).press, lessThan(purchaseAt(1.4).press), reason: 'he lands on it');
    final before = maxAt(kPurchasePress);
    expect((before.across, before.up, before.down, before.grown, before.jump), (0, 0, 0, 0, 0));
    expect((before.wide, before.tall, before.tilt), (1, 1, 0));
    // Crouch, leap, slam, bounce.
    expect(maxAt(0.5).tall, lessThan(0.75));
    expect(maxAt(0.55).up, 0);
    expect(maxAt(1.0).tall, greaterThan(1.1), reason: 'stretched in the air');
    expect(maxAt(1.0).tilt, isNot(0));
    expect(maxAt(1.49).face, CoachMaxShop.determined);
    final landed = maxAt(1.5);
    expect((landed.across, landed.up, landed.down, landed.grown, landed.tilt), (1, 1, 1, 1, 0));
    expect(landed.tall, lessThan(0.7));
    expect(maxAt(2.1).tall, closeTo(1, 1e-9));
    // What he knocks away, when.
    for (final (k, from, to) in [
      (Knock.bubble, 0.95, 1.7), (Knock.name, 1.2, 1.9), (Knock.price, 1.2, 1.9), //
      (Knock.button, 1.4, 2.1), (Knock.footnote, 1.35, 2.1),
    ]) {
      expect((k.at(from), k.at(to)), (0, 1), reason: '$k');
      expect(k.at((from + to) / 2), closeTo(0.5, 1e-9));
    }
    // The coins, then the ka-ching.
    expect((purchaseAt(2.5).paid, purchaseAt(3.95).paid), (0, 1));
    expect(purchaseAt(3).chip, 1);
    var gulps = 0;
    for (var ms = 2100; ms < 4000; ms += 5) {
      if (maxAt(ms / 1000).face == CoachMaxShop.gulp &&
          maxAt((ms - 5) / 1000).face != CoachMaxShop.gulp) {
        gulps++;
      }
    }
    expect(gulps, kPurchaseCoins);
    expect(maxAt(4.15).tall, lessThan(0.85));
    expect((maxAt(4.2).face, maxAt(4.25).face), (CoachMaxShop.keeper, CoachMaxShop.cash));
    expect(maxAt(4.5).jump, closeTo(1, 1e-9));
    expect(purchaseAt(4.5).hop, greaterThan(0.5));
    expect((purchaseAt(4.55).bubble, purchaseAt(4.85).bubble), (0, 1));
    expect((purchaseAt(5.1).rise, purchaseAt(5.7).rise), (0, 1));
    final end = maxAt(5.7), page = purchaseAt(5.7);
    for (final v in [page.chip, page.hop, end.jump, end.tilt, end.tall - 1, end.wide - 1]) {
      expect(v, closeTo(0, 1e-9));
    }
    for (var i = 0; i < 6; i++) {
      expect(medalEntrance(1, i).drop, 0);
      expect(medalEntrance(1, i).swing, closeTo(0, 1e-9));
    }
  });

  test('a burst icon pops, settles, stays 0.6 s, then drops and is gone', () {
    expect(burstAt(4.3), isNull);
    expect(burstAt(4.45)!.reach, closeTo(0.6, 1e-9));
    expect(burstAt(4.45)!.scale, closeTo(1.4, 1e-9));
    for (final s in [4.61, 4.9, 5.19]) {
      final i = burstAt(s)!;
      expect((i.reach, i.fall), (1.0, 0.0));
      expect(i.scale, closeTo(1, 1e-9));
    }
    expect(burstAt(5.45)!.scale, lessThan(0.6));
    expect(burstAt(5.45)!.fall, greaterThan(0.5));
    expect(burstAt(5)!.turn, greaterThan(burstAt(4.7)!.turn));
    expect(burstAt(5.5), isNull);
    expect(kBurst, hasLength(kPurchaseCoins));
  });

  for (final width in [390.0, 360.0]) {
    testWidgets('all twelve icons can be seen around Coach Max at $width wide', (t) async {
      phone(t, Size(width, 844));
      final data = ValueNotifier<ShopData>((items: shopCatalogue(), coins: 1000, level: 20));
      final page = GlobalKey();
      await t.pumpWidget(RepaintBoundary(
        key: page,
        child: app(FittingRoomPage(
          itemId: 'sunflower',
          data: data,
          avatarId: ValueNotifier('bear'),
          onBuy: (_) async => true,
          onWear: (_) async => false,
        )),
      ));
      await t.tap(find.byType(ElevatedButton));
      await t.pump();
      final clock = t.widget<PurchaseOverlay>(find.byType(PurchaseOverlay)).clock
          as AnimationController;
      clock.forward(from: 5 / 5.7);
      await t.pump();
      final centre = t.getCenter(find.byType(AnimatedCoachMax).last);
      final image =
          await (page.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
      final bytes = (await t.runAsync(() => image.toByteData(format: ui.ImageByteFormat.rawRgba)))!;
      const cream = Color(0xFFF8E7C9), green = Color(0xFF50C878);
      const stars = [cream, green, cream, green, cream, green];
      for (var i = 0; i < 12; i++) {
        final at = centre + kBurst[i] * (width / 390);
        final o = (at.dy.round() * image.width + at.dx.round()) * 4;
        final pixel = Color.fromARGB(
            bytes.getUint8(o + 3), bytes.getUint8(o), bytes.getUint8(o + 1), bytes.getUint8(o + 2));
        if (i.isOdd) {
          expect(pixel, stars[i ~/ 2], reason: 'star $i');
        } else {
          expect(pixel.r > pixel.g && pixel.g > pixel.b * 1.5 && pixel.r > 0.4, isTrue,
              reason: 'coin $i is $pixel');
        }
      }
      image.dispose();
      await close(t);
    });
  }

  testWidgets('Emerald Ink has the approved mockup\'s colours, the header chips included', (t) async {
    phone(t);
    await t.pumpWidget(app(const ShopPage(), reduce: true));
    await settle(t);
    final s = ShopColours.of(t.element(find.byType(ShopStripes)));
    const chip = Color(0xFF0B1F1A);
    expect((s.stripeLight, s.stripeDark), (const Color(0xFF1B4C40), const Color(0xFF143A30)));
    expect(s.fadeFrom, 0.55);
    expect(s.floorDark, Color.alphaBlend(chip.withAlpha(217), const Color(0xFF143A30)));
    expect((s.wood, s.woodEdge), (const Color(0xFFB7793D), const Color(0xFF7A4A22)));
    expect((s.awning, s.cream), (const Color(0xFFEA580C), const Color(0xFFF8E7C9)));
    expect(s.rare, const Color(0xFFFF6F5E));
    expect(s.rareCard, const [Color(0xFF3A1F1C), Color(0xFF143A30)]);
    expect(s.rail, const [Color(0xFFE9C46A), Color(0xFF8B5A2B)]);
    expect((s.gold, s.medal), (const Color(0xFFFBBF24), const Color(0xFF1B4C40)));
    expect(s.ribbon, const [Color(0xFFEA580C), Color(0xFFF8E7C9)]);
    expect((s.room, s.roomInk), (const Color(0xFF12352C), const Color(0xFFF8E7C9)));
    expect(s.stars, const [Color(0xFFF8E7C9), Color(0xFF50C878)]);

    // Coach Max's bubble, the same as in the fitting room.
    final bubble = find.widgetWithText(ShopBubble, 'Fresh picks today!');
    final card = t.widget<Container>(
        find.descendant(of: bubble, matching: find.byType(Container)).first);
    final look = card.decoration! as BoxDecoration;
    expect((look.color, look.borderRadius), (const Color(0xFFF8E7C9), BorderRadius.circular(14)));
    for (final (text, ink) in [
      ('Fresh picks today!', const Color(0xFF0B1F1A)),
      ('Coach Max · AI', const Color(0xFF215D4E)),
    ]) {
      final words = find.descendant(of: bubble, matching: find.text(text));
      expect(t.widget<Text>(words).style!.color, ink, reason: text);
    }

    // Only the Shop's header: the page around it keeps the skin's clay.
    AppColors at(Type w) => AppColors.of(t.element(find.byType(w).first));
    expect(at(HeaderCircleButton).claySurface, chip);
    expect(at(ShopStripes).claySurface, isNot(chip));

    // Each medal's border: gold, or the ring's own colour.
    for (final m in t.widgetList<ShopPreview>(shelfMedal)) {
      final disc = t.widget<Container>(
          find.descendant(of: find.byWidget(m), matching: find.byType(Container)).first);
      final border = (disc.decoration! as BoxDecoration).border! as Border;
      expect(border.top.color,
          m.item.category == kShopRing ? hexToColor(m.item.colorHex!) : s.gold);
    }
    await close(t);
  });

  for (final MapEntry(key: name, value: palette) in _themes.entries) {
    testWidgets('text reads on every wall and card in $name', (t) async {
      late ShopColours s;
      late AppColors c;
      await t.pumpWidget(app(Builder(builder: (context) {
        s = ShopColours.of(context);
        c = AppColors.of(context);
        return const SizedBox();
      }), palette: palette));
      for (final wall in [...s.walls, ...s.rareCard, s.room]) {
        expect(AppColors.contrastRatio(s.ink, wall), greaterThanOrEqualTo(4.5), reason: '$wall');
      }
      expect(AppColors.contrastRatio(s.label, s.room), greaterThanOrEqualTo(4.0));
      expect(AppColors.contrastRatio(s.bubble.ink, s.bubble.paper), greaterThanOrEqualTo(4.5));
      expect(AppColors.contrastRatio(s.bubble.muted, s.bubble.paper), greaterThanOrEqualTo(4.0));
      for (final bg in [c.cardBackground, s.room, ...s.rareCard]) {
        expect(AppColors.contrastRatio(c.subtleText, bg), greaterThanOrEqualTo(4.0), reason: '$bg');
      }
      // The header's ink is measured against the page background, so it has to
      // hold on the stripes behind it too.
      final headerInk = c.readableForeground(palette.background);
      for (final wall in [s.stripeLight, s.stripeDark]) {
        expect(AppColors.contrastRatio(headerInk, wall), greaterThanOrEqualTo(4.5));
        expect(AppColors.contrastRatio(c.inkMuted, wall), greaterThanOrEqualTo(4.5),
            reason: 'the XP text');
        expect(AppColors.contrastRatio(s.headerChip ?? c.claySurface, wall), greaterThan(1.15),
            reason: 'the XP track and the pills');
      }
      await t.pump(const Duration(seconds: 1));
    });
  }
}
