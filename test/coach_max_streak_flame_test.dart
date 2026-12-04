import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/widgets/avatars/animated_coach_max.dart';

Widget _max(Widget child, {bool reduce = false}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduce),
    child: Scaffold(
      body: Center(
        child: RepaintBoundary(key: const ValueKey('shot'), child: child),
      ),
    ),
  ),
);

void main() {
  group('no streak: the plain flame, unchanged', () {
    // Goldens captured from the painter before the streak badge existed.
    testWidgets('still happy pose', (t) async {
      await t.pumpWidget(
        _max(
          const AnimatedCoachMax(
            size: 130,
            mood: CoachMaxMood.happy,
            animate: false,
          ),
        ),
      );
      await expectLater(
        find.byKey(const ValueKey('shot')),
        matchesGoldenFile('goldens/coach_max_happy_still.png'),
      );
    });

    testWidgets('happy at 1.3 s with the speaker pulse', (t) async {
      await t.pumpWidget(
        _max(
          const AnimatedCoachMax(
            size: 130,
            mood: CoachMaxMood.happy,
            speakerPulse: true,
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 1300));
      await expectLater(
        find.byKey(const ValueKey('shot')),
        matchesGoldenFile('goldens/coach_max_happy_1300ms.png'),
      );
      await t.pumpWidget(const SizedBox());
    });
  });
}
