import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/pages/shop/fitting_room_page.dart';
import 'package:gym_buddy_app/pages/shop/shop_scene.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/avatars/animated_coach_max.dart';
import 'package:gym_buddy_app/widgets/coin_glyph.dart';

import 'support/shop_items.dart';

/// The fitting room against the owner's 390 x 844 mockup (2026-12-24), with
/// the phone's own font: the test font is so wide that its lines wrap.
void main() {
  setUpAll(() async {
    final fonts = '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
    final roboto = FontLoader('Roboto');
    for (final weight in ['Regular', 'Medium', 'Bold', 'Black']) {
      final bytes = File('$fonts/Roboto-$weight.ttf').readAsBytesSync();
      roboto.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await roboto.load();
  });

  /// The page on a phone with a status bar and a gesture bar.
  Future<void> open(WidgetTester t, Size size, EdgeInsets safe,
      {double scale = 1, bool rare = false}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final bars = FakeViewPadding(top: safe.top, bottom: safe.bottom);
    t.view.padding = bars;
    t.view.viewPadding = bars;
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: FittingRoomPage(
        itemId: 'mint',
        data: ValueNotifier((items: shopCatalogue(), coins: 1000, level: 20)),
        avatarId: ValueNotifier('bear'),
        onBuy: (_) async => true,
        onWear: (_) async => false,
        rare: rare,
      ),
    ));
    await t.pump(const Duration(milliseconds: 400));
  }

  const mockup = Size(390, 844), bars = EdgeInsets.only(top: 47, bottom: 34);
  final preview = find.byType(ShopPreview);
  final small = find.byWidgetPredicate((w) => w is AnimatedCoachMax && w.size == 46);
  final big = find.byWidgetPredicate((w) => w is AnimatedCoachMax && w.size == kMaxLanded);
  const footnote = 'Bought items stay in your Wardrobe.';

  testWidgets('has the mockup\'s sizes and places at 390 x 844', (t) async {
    await open(t, mockup, bars, rare: true);
    Matcher near(double v) => closeTo(v, 1.5);
    final circle = t.getRect(preview);
    expect(circle.width, near(252));
    expect(circle.top, near(184));
    expect(circle.center.dx, near(195));
    final p = t.widget<ShopPreview>(preview);
    expect((p.border, p.art), (10.0, 232.0));
    final label = t.getRect(find.text('TRYING ON'));
    expect(label.left, 28);
    expect(label.top, near(114));
    final style = t.widget<Text>(find.text('TRYING ON')).style!;
    expect((style.color, style.fontWeight), (const Color(0xFFFBBF24), FontWeight.w900));
    expect(t.getRect(find.text('Mint Frost Ring')).top, near(530));
    expect(t.getRect(small).top, near(589));
    expect(t.getRect(small).left, near(14));
    expect(t.getRect(find.byType(ElevatedButton)), rectMoreOrLessEquals(const Rect.fromLTRB(14, 645, 376, 697), epsilon: 1.5));
    expect(t.getRect(find.text(footnote)).top, near(707));

    double font(String text) => t.widget<Text>(find.text(text)).style!.fontSize!;
    for (final (text, size) in [
      ('Fitting room', 22.0),
      ('1000', 17.0),
      ('TRYING ON', 12.0),
      ('Mint Frost Ring', 24.0),
      ("This week's rare", 13.0),
      ('350', 20.0),
      ('Looking good!', 13.0),
      ('Coach Max · AI', 12.0),
      ('Buy · 350 coins', 17.0),
      (footnote, 12.0),
    ]) {
      expect(font(text), size, reason: text);
    }
    final coins = [for (final c in t.widgetList<CoinGlyph>(find.byType(CoinGlyph))) c.size];
    expect(coins, contains(21.0));
    expect(t.getSize(find.byType(BackButton)), const Size(48, 48));
    final disc = find.descendant(of: find.byType(BackButton), matching: find.byType(Material));
    expect(t.getSize(disc.first), const Size(44, 44));
    expect(t.getRect(disc.first).left, 14);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the podium is the mockup\'s two discs, narrower than the preview', (t) async {
    await open(t, mockup, bars);
    final podium = find.byKey(const ValueKey('podium'));
    final painter = t.widget<CustomPaint>(podium).painter!;
    final circle = t.widget<ShopPreview>(preview).size;
    final discs = <(Rect, Color)>[];
    var beams = 0;
    // Every call, so a rim, a side or an outline cannot come back unseen.
    expect(
      (Canvas canvas) => painter.paint(canvas, t.getSize(podium)),
      paints
        ..everything((method, args) {
          if (method == #drawOval) {
            discs.add((args[0] as Rect, (args[1] as Paint).color));
          } else if (method == #drawPath) {
            beams++;
            final light = (args[1] as Paint).color;
            expect(light.toARGB32() & 0xFFFFFF, 0xFBBF24);
            expect(light.a, inInclusiveRange(0.069, 0.131));
          } else {
            expect(method, #translate, reason: 'nothing else is drawn or scaled');
          }
          return true;
        }),
    );
    expect(beams, 1);
    for (final (rect, _) in discs) {
      expect(rect.width, lessThan(circle));
      expect(rect.center.dx, 181);
    }
    expect([for (final (_, colour) in discs) colour.toARGB32()], [0xFF06140F, 0xFF1B4C40]);
    expect([for (final (rect, _) in discs) rect.size], const [Size(236, 44), Size(200, 30)]);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('what Coach Max says is dark on cream, before and after buying', (t) async {
    await open(t, mockup, bars);
    void expectCream(String line) {
      final bubble = find.widgetWithText(ShopBubble, line);
      final card = t.widget<Container>(
          find.descendant(of: bubble, matching: find.byType(Container)).first);
      final look = card.decoration! as BoxDecoration;
      expect((look.color, look.borderRadius),
          (const Color(0xFFF8E7C9), BorderRadius.circular(14)));
      Color ink(String text) => t
          .widget<Text>(find.descendant(of: bubble, matching: find.text(text)))
          .style!
          .color!;
      expect((ink(line), ink('Coach Max · AI')),
          (const Color(0xFF0B1F1A), const Color(0xFF215D4E)));
    }

    expectCream('Looking good!');
    await t.tap(find.byType(ElevatedButton));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    await t.tapAt(const Offset(195, 300));
    await t.pump();
    expectCream('Ka-ching! Pleasure doing business.');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('on a taller phone the circle keeps 65 % and every gap gets the same', (t) async {
    List<double> gaps() {
      double top(Finder f) => t.getRect(f).top;
      double bottom(Finder f) => t.getRect(f).bottom;
      final name = find.text('Mint Frost Ring'), button = find.byType(ElevatedButton);
      return [
        top(name) - bottom(preview),
        top(small) - bottom(name),
        top(button) - bottom(small),
        t.view.physicalSize.height - bottom(find.text(footnote)),
      ];
    }

    await open(t, mockup, bars);
    final before = gaps();
    await open(t, const Size(390, 924), bars);
    final after = gaps();
    expect(t.getSize(preview).width, 252);
    for (var i = 0; i < 4; i++) {
      expect(after[i] - before[i], closeTo(20, 0.6), reason: 'gap $i');
    }
    await open(t, const Size(412, 915), const EdgeInsets.only(top: 32, bottom: 24)); // Pixel 7a
    expect(t.getRect(preview).width / 412, closeTo(0.65, 0.005));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('the circle gives way on a short screen and to large text, and only then', (t) async {
    await open(t, mockup, bars);
    expect(t.getRect(preview).width, closeTo(252, 0.5));
    for (final (size, scale) in [(const Size(360, 640), 1.0), (mockup, 2.0)]) {
      await open(t, size, const EdgeInsets.only(top: 24), scale: scale);
      expect(t.takeException(), isNull);
      final circle = t.getRect(preview);
      expect(circle.width, inInclusiveRange(100, size.width * 0.64));
      expect(circle.width, closeTo(circle.height, 0.01));
      // Everything still fits without scrolling.
      final scroll = t.state<ScrollableState>(find.byType(Scrollable).first).position;
      expect(scroll.maxScrollExtent, 0);
      expect(t.getRect(find.text(footnote)).bottom, lessThanOrEqualTo(size.height));
    }
    await t.pumpWidget(const SizedBox());
  });

  // Skipping goes straight to the end state; the times are in shop_page_test.
  testWidgets('Coach Max takes over at the mockup\'s places', (t) async {
    // A 24 px gesture bar: a 34 px one lifts the button, and him, clear of it.
    await open(t, mockup, const EdgeInsets.only(top: 47, bottom: 24));
    final from = t.getCenter(small);
    expect(from.dx, closeTo(37, 1));
    expect(from.dy, closeTo(612, 1.5));
    await t.tap(find.byType(ElevatedButton));
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    // He leaps from exactly where he stood.
    expect(small, findsNothing);
    expect((t.getCenter(big) - from).distance, lessThan(4));
    await t.tapAt(const Offset(195, 300));
    await t.pump();
    final max = t.getRect(big);
    expect(max.width, closeTo(170, 0.5));
    expect(max.center.dx, closeTo(195, 0.5));
    expect(max.center.dy, closeTo(660, 0.5));
    final button = t.getRect(find.widgetWithText(ElevatedButton, 'Yours! Put it on'));
    expect(button, rectMoreOrLessEquals(const Rect.fromLTRB(14, 766, 376, 818), epsilon: 0.5));
    final bubble = t.getRect(find.byType(ShopBubble).last);
    expect((bubble.left, bubble.right), (34, 356));
    expect(bubble.top, closeTo(478, 0.5));
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('nothing he knocks away is cut off by the scroll view', (t) async {
    await open(t, mockup, bars);
    await t.tap(find.byType(ElevatedButton));
    await t.pump();
    await t.pump(const Duration(milliseconds: 1000));
    final scroll = find.byType(SingleChildScrollView);
    expect(t.widget<SingleChildScrollView>(scroll).clipBehavior, Clip.none);
    // Text too large to fit: what is out of sight must not show through.
    await open(t, const Size(360, 640), const EdgeInsets.only(top: 24), scale: 3.1);
    await t.tap(find.byType(ElevatedButton));
    await t.pump();
    await t.pump(const Duration(milliseconds: 1000));
    expect(t.widget<SingleChildScrollView>(scroll).clipBehavior, Clip.hardEdge);
    await t.pumpWidget(const SizedBox());
  });
}
