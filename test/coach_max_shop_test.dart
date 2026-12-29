import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/widgets/avatars/animated_coach_max.dart';

Widget _max(Widget child) => MaterialApp(
  home: Scaffold(
    body: Center(
      child: RepaintBoundary(key: const ValueKey('shot'), child: child),
    ),
  ),
);

void main() {
  // Captured from the painter before the shopkeeper option existed: every
  // other Coach Max in the app must stay pixel for pixel the same.
  group('without the shop option he is unchanged', () {
    for (final (name, max) in [
      ('idle_still', const AnimatedCoachMax(size: 130, animate: false)),
      (
        'worried_still',
        const AnimatedCoachMax(
          size: 130,
          mood: CoachMaxMood.worried,
          animate: false,
        ),
      ),
      (
        'face_only',
        const AnimatedCoachMax(size: 40, faceOnly: true, animate: false),
      ),
      ('idle_1300ms', const AnimatedCoachMax(size: 130)),
    ]) {
      testWidgets(name, (t) async {
        await t.pumpWidget(_max(max));
        await t.pump(const Duration(milliseconds: 1300));
        await expectLater(
          find.byKey(const ValueKey('shot')),
          matchesGoldenFile('goldens/coach_max_$name.png'),
        );
        await t.pumpWidget(const SizedBox());
      });
    }
  });

  testWidgets('the shop option draws an outfit and a face for each moment', (t) async {
    await t.pumpWidget(_max(Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (mood, shop) in [
          (CoachMaxMood.idle, CoachMaxShop.keeper),
          (CoachMaxMood.happy, CoachMaxShop.keeper),
          (CoachMaxMood.idle, CoachMaxShop.cash),
          (CoachMaxMood.idle, CoachMaxShop.short),
          (CoachMaxMood.idle, CoachMaxShop.determined),
          (CoachMaxMood.idle, CoachMaxShop.gulp),
        ])
          AnimatedCoachMax(size: 130, mood: mood, shop: shop, animate: false),
      ],
    )));
    await expectLater(
      find.byKey(const ValueKey('shot')),
      matchesGoldenFile('goldens/coach_max_shop_faces.png'),
    );
  });
}
