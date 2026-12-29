import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/home/glass_card.dart';
import 'package:gym_buddy_app/home/scene_colors.dart';

void main() {
  Future<Color Function(int, int)> shot(WidgetTester t, {required bool blur}) async {
    t.view.physicalSize = const Size(200, 200);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(Center(
      child: RepaintBoundary(
        // White above, black below: a hard edge at the card's middle.
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.white, Colors.white, Colors.black, Colors.black],
              stops: [0, .5, .5, 1],
            ),
          ),
          child: SizedBox.square(
            dimension: 200,
            child: GlassCard(margin: const EdgeInsets.all(50), blur: blur, child: const SizedBox.expand()),
          ),
        ),
      ),
    ));
    final box = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary));
    final bytes = (await t.runAsync(() async =>
        (await box.toImage()).toByteData(format: ui.ImageByteFormat.rawRgba)))!;
    return (x, y) {
      final i = (y * 200 + x) * 4;
      return Color.fromARGB(255, bytes.getUint8(i), bytes.getUint8(i + 1), bytes.getUint8(i + 2));
    };
  }

  Color over(Color back, double alpha) =>
      Color.alphaBlend(SceneColors.glass.withValues(alpha: alpha), back);
  Matcher near(Color c) => isSameColorAs(c, threshold: .02);

  testWidgets('without blur: 80 % solid, the edge behind it stays sharp', (t) async {
    final px = await shot(t, blur: false);
    expect(find.byType(BackdropFilter), findsNothing);
    expect(px(100, 90), near(over(Colors.white, .8)));
    expect(px(100, 110), near(over(Colors.black, .8)));
  });

  testWidgets('with blur: 52 %, the edge behind it is soft', (t) async {
    final px = await shot(t, blur: true);
    expect(find.byType(BackdropFilter), findsOneWidget);
    expect(px(100, 95).r, lessThan(over(Colors.white, .52).r - .05));
    expect(px(100, 105).r, greaterThan(over(Colors.black, .52).r + .05));
  });

  testWidgets('a bright line inside the top, and the shadow only outside', (t) async {
    final px = await shot(t, blur: false);
    final inside = px(100, 60);
    expect(px(100, 51).computeLuminance(), greaterThan(inside.computeLuminance())); // under the 1 px rim
    expect(px(100, 52), near(inside));
    // White is behind the sides of the card's top half: darker close by.
    expect(px(48, 95).r, lessThan(.95));
    expect(px(10, 20).r, 1);
    expect(inside, near(over(Colors.white, .8)));
  });
}
