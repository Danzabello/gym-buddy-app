import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/avatars/animated_coach_max.dart';

Widget _max(Widget child, {bool reduce = false}) => MaterialApp(
  theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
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

  group('timeline', () {
    test('ticks only when the streak went up', () {
      final before = streakFlameAt(1.0, 8, 7);
      expect((before.number, before.old, before.scale), (7, null, 1.0));

      final rolling = streakFlameAt(2.2, 8, 7);
      expect((rolling.number, rolling.old), (8, 7));
      expect(rolling.roll, inExclusiveRange(0, 1));

      final flare = streakFlameAt(2.7, 8, 7);
      expect((flare.number, flare.old), (8, null));
      expect(flare.scale, closeTo(1.28, 0.01));
      expect(flare.burst, inExclusiveRange(0, 1));

      final after = streakFlameAt(5.0, 8, 7);
      expect(
        (after.number, after.old, after.scale, after.burst, after.flicker),
        (8, null, 1.0, 0.0, 1.0),
      );
    });

    for (final previous in [null, 8, 9]) {
      test('previous $previous: the final number throughout, no tick, still a flare', () {
        for (final s in [0.0, 1.0, 2.2, 2.7, 5.0]) {
          final f = streakFlameAt(s, 8, previous);
          expect((f.number, f.old), (8, null), reason: 'at $s s');
          if (s == 2.7) {
            expect(f.scale, greaterThan(1.2), reason: 'flare at $s s');
            expect(f.burst, greaterThan(0), reason: 'sparks at $s s');
          } else {
            expect((f.scale, f.burst), (1.0, 0.0), reason: 'at $s s');
          }
        }
      });
    }
  });

  group('streak badge', () {
    dynamic painterOf(WidgetTester t) => t
        .widget<CustomPaint>(
          find.descendant(
            of: find.byType(AnimatedCoachMax),
            matching: find.byType(CustomPaint),
          ),
        )
        .painter;

    testWidgets('0 or null draws the plain flame', (t) async {
      for (final streak in [null, 0, -3]) {
        await t.pumpWidget(
          _max(AnimatedCoachMax(streak: streak, animate: false)),
        );
        expect(painterOf(t).streak, isNull, reason: '$streak');
        expect(
          find.bySemanticsLabel('Coach Max, AI coach avatar'),
          findsOneWidget,
        );
      }
    });

    testWidgets('animating: hands the painter both counts', (t) async {
      await t.pumpWidget(
        _max(const AnimatedCoachMax(streak: 8, previousStreak: 7)),
      );
      await t.pump(const Duration(milliseconds: 500));
      expect((painterOf(t).streak, painterOf(t).previousStreak), (8, 7));
      expect(
        find.bySemanticsLabel('Coach Max, AI coach avatar, 8 day streak'),
        findsOneWidget,
      );
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('remove animations: the final number only, no ticker', (
      t,
    ) async {
      await t.pumpWidget(
        _max(
          const AnimatedCoachMax(
            mood: CoachMaxMood.happy,
            streak: 8,
            previousStreak: 7,
          ),
          reduce: true,
        ),
      );
      await t.pumpAndSettle(); // times out if a ticker runs
      expect((painterOf(t).streak, painterOf(t).previousStreak), (8, null));
      expect(painterOf(t).t, 0.0);
      expect(painterOf(t).still, isTrue, reason: 'stands upright, no lean');
      final f = streakFlameAt(0, 8, null);
      expect(
        (f.number, f.old, f.scale, f.burst, f.flicker),
        (8, null, 1.0, 0.0, 0.0),
      );
    });

    test('three digits shrink to fit inside the core, one digit does not', () {
      for (final n in [7, 42, 100, 999]) {
        final (:tp, :fit) = streakNumberLayout(n, const Color(0xFF000000));
        expect(
          tp.width * fit,
          lessThanOrEqualTo(kStreakNumberMaxWidth),
          reason: '$n',
        );
        if (n == 7) expect(fit, 1.0);
        if (n == 999) expect(fit, lessThan(1.0));
        tp.dispose();
      }
    });

    testWidgets('a three digit badge paints at every stage', (t) async {
      await t.pumpWidget(
        _max(
          const AnimatedCoachMax(
            size: 130,
            mood: CoachMaxMood.happy,
            streak: 100,
            previousStreak: 99,
          ),
        ),
      );
      // 0.5 s, then 2.2 s (rolling), 2.7 s (flare and sparks), 4.0 s.
      for (final ms in [500, 1700, 500, 1300]) {
        await t.pump(Duration(milliseconds: ms));
        expect(t.takeException(), isNull);
      }
      await t.pumpWidget(const SizedBox());
    });
  });
}
