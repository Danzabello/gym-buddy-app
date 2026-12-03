import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/pages/finish_flow.dart';
import 'package:gym_buddy_app/services/coach_max_service.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/avatars/animated_bear.dart';
import 'package:gym_buddy_app/widgets/avatars/animated_coach_max.dart';
import 'package:gym_buddy_app/widgets/avatars/avatar_rig.dart';
import 'package:gym_buddy_app/widgets/streak_badge.dart';
import 'package:gym_buddy_app/widgets/workout_schedule_card.dart' show Person;
import 'package:gym_buddy_app/widgets/workout_celebration.dart';
import 'package:gym_buddy_app/widgets/workout_checkin_sheet.dart'
    show kCoachMaxAiNote;

/// Pumps an app and returns a context under its Navigator. The MediaQuery
/// override sits above the Navigator so the overlay entry sees it.
Future<BuildContext> _app(
  WidgetTester t, {
  bool reduce = false,
  double textScale = 1,
}) async {
  late BuildContext ctx;
  await t.pumpWidget(
    MaterialApp(
      theme: AppTheme.dark,
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(
          disableAnimations: reduce,
          textScaler: TextScaler.linear(textScale),
        ),
        child: child!,
      ),
      home: Builder(
        builder: (c) {
          ctx = c;
          return const Scaffold();
        },
      ),
    ),
  );
  return ctx;
}

/// Shows the card and lets its first frame start the timeline. [done] is the
/// future show() returned.
Future<({Future<void> done})> _show(
  WidgetTester t,
  BuildContext ctx, {
  String type = 'Cardio',
  int? duration = 45,
  String? buddy,
  CelebrationBuddy? pair,
}) async {
  final done = WorkoutCelebration.show(
    ctx,
    workoutType: type,
    duration: duration,
    buddyName: buddy,
    buddy: pair,
  );
  await t.pump();
  return (done: done);
}

/// Hides the card and lets the exit fade and its timers run out.
Future<void> _close(WidgetTester t) async {
  WorkoutCelebration.hide();
  await _fadeOut(t);
}

/// One frame starts the 400 ms exit, the next ends it and removes the entry.
Future<void> _fadeOut(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(seconds: 1));
}

final _note = find.text(kCoachMaxAiNote);
final _flame = find.byKey(const ValueKey('celebration-flame'));
final _sparks = find.byKey(const ValueKey('celebration-sparks'));
Finder _frame(String who) => find.byKey(ValueKey('celebration-frame-$who'));
Finder _head(String who) => find.byKey(ValueKey('celebration-head-$who'));

/// The visible count inside the flame badge, or null when it shows none.
String? _count(WidgetTester t) {
  final texts = find.descendant(of: _flame, matching: find.byType(Text));
  // The AnimatedSwitcher keeps the outgoing count while it fades; only its
  // fades count here, not the card's or the badge's entrance.
  final shown = [
    for (final e in texts.evaluate())
      if (t
          .widgetList<FadeTransition>(
            find.descendant(
              of: _flame,
              matching: find.ancestor(
                of: find.byWidget(e.widget),
                matching: find.byType(FadeTransition),
              ),
            ),
          )
          .every((f) => f.opacity.value > 0.99))
        (e.widget as Text).data,
  ];
  return shown.isEmpty ? null : shown.single;
}

BoxDecoration _decoration(WidgetTester t, String who) =>
    t.widget<Container>(_frame(who)).decoration! as BoxDecoration;

const _blue = Color(0xFF60A5FA);
const _pair = CelebrationBuddy(
  id: 'u2',
  avatarId: 'wolf', // no rig yet: the bear
  colour: _blue,
  myAvatarId: 'bear',
  streak: 13,
  streakBefore: 12,
);
final _arcs = find.byKey(const ValueKey('celebration-arcs'));
final _equaliser = find.byKey(const ValueKey('celebration-equaliser'));

/// Opacity of every fade between [f] and the root.
List<double> _fades(WidgetTester t, Finder f) => [
      for (final w in t.widgetList<FadeTransition>(
        find.ancestor(of: f, matching: find.byType(FadeTransition)),
      ))
        w.opacity.value,
    ];

void main() {
  test('tiers follow the minute thresholds, unknown is Nice Work', () {
    const cases = <int?, (String, IconData)>{
      29: ('Nice Work', Icons.thumb_up),
      30: ('Great Job', Icons.star),
      44: ('Great Job', Icons.star),
      45: ('Awesome Work', Icons.local_fire_department),
      59: ('Awesome Work', Icons.local_fire_department),
      60: ('Incredible', Icons.fitness_center),
      89: ('Incredible', Icons.fitness_center),
      90: ('Beast Mode', Icons.pets),
      null: ('Nice Work', Icons.thumb_up),
    };
    cases.forEach((minutes, want) {
      final tier = celebrationTier(minutes);
      expect((tier.label, tier.icon), want, reason: '$minutes min');
    });
  });

  testWidgets('isShowing follows show and hide', (tester) async {
    final ctx = await _app(tester);
    expect(WorkoutCelebration.isShowing, isFalse);
    final (:done) = await _show(tester, ctx);
    expect(WorkoutCelebration.isShowing, isTrue);
    WorkoutCelebration.hide();
    expect(WorkoutCelebration.isShowing, isFalse);
    await done;
    // Let the exit fade, the cancelled stay timer run out.
    await _fadeOut(tester);
    await tester.pump(kCelebrationStay);
    expect(WorkoutCelebration.isShowing, isFalse);
    expect(find.text('Continue'), findsNothing);
  });

  testWidgets('auto-dismisses at kCelebrationStay and completes the future',
      (tester) async {
    final ctx = await _app(tester);
    var finished = false;
    final done = WorkoutCelebration.show(ctx, workoutType: 'Cardio');
    done.then((_) => finished = true);
    await tester.pump(kCelebrationStay - const Duration(milliseconds: 1));
    expect(WorkoutCelebration.isShowing, isTrue);
    expect(finished, isFalse);
    await tester.pump(const Duration(milliseconds: 1));
    expect(WorkoutCelebration.isShowing, isFalse);
    expect(finished, isTrue);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Continue'), findsNothing);
  });

  testWidgets('an early hide cancels its timer: a later card is not hidden by it',
      (tester) async {
    final ctx = await _app(tester);
    await _show(tester, ctx);
    await tester.pump(const Duration(seconds: 2));
    WorkoutCelebration.hide();
    await tester.pump(const Duration(milliseconds: 500));
    await _show(tester, ctx, type: 'Yoga');
    // Past the first card's 8 s mark; the second card is 6 s in.
    await tester.pump(const Duration(seconds: 6));
    expect(WorkoutCelebration.isShowing, isTrue);
    expect(find.text('Yoga'), findsOneWidget);
    // The second card's own stay.
    await tester.pump(const Duration(seconds: 2));
    expect(WorkoutCelebration.isShowing, isFalse);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('Continue dismisses', (tester) async {
    final ctx = await _app(tester);
    final (:done) = await _show(tester, ctx);
    await tester.pump(const Duration(seconds: 3));
    await tester.tap(find.text('Continue'));
    expect(WorkoutCelebration.isShowing, isFalse);
    await done;
    await _fadeOut(tester);
    expect(find.text('Continue'), findsNothing);
  });

  testWidgets('Continue is announced as a button', (tester) async {
    final ctx = await _app(tester);
    final handle = tester.ensureSemantics();
    await _show(tester, ctx);
    await tester.pump(const Duration(seconds: 3));
    expect(
      tester.getSemantics(find.text('Continue')),
      matchesSemantics(
        label: 'Continue',
        isButton: true,
        hasTapAction: true,
        hasFocusAction: true,
        isFocusable: true,
      ),
    );
    await _close(tester);
    handle.dispose();
  });

  testWidgets('a teardown without hide releases isShowing and the future',
      (tester) async {
    final ctx = await _app(tester);
    var finished = false;
    final (:done) = await _show(tester, ctx);
    done.then((_) => finished = true);
    await tester.pumpWidget(const SizedBox());
    expect(WorkoutCelebration.isShowing, isFalse);
    expect(finished, isTrue);
    // The stay timer was cancelled with it.
    await tester.pump(kCelebrationStay);
  });

  testWidgets('no emoji in any tier, with or without a buddy', (tester) async {
    final ctx = await _app(tester);
    final emoji = RegExp(
      r'[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{2B00}-\u{2BFF}\u{FE0F}]',
      unicode: true,
    );
    for (final minutes in [null, 10, 30, 45, 60, 90]) {
      for (final buddy in [null, 'Sam', '']) {
        await _show(tester, ctx, duration: minutes, buddy: buddy);
        await tester.pump(const Duration(seconds: 3));
        final texts = [
          for (final r in tester.widgetList<RichText>(find.byType(RichText)))
            r.text.toPlainText(),
        ];
        expect(texts, contains('Workout completed'));
        for (final s in texts) {
          expect(emoji.hasMatch(s), isFalse, reason: s);
        }
        await _close(tester);
      }
    }
  });

  testWidgets('the buddy line hides when solo and falls back to your buddy',
      (tester) async {
    final ctx = await _app(tester);
    await _show(tester, ctx);
    expect(find.textContaining('Great workout with'), findsNothing);
    await _close(tester);

    await _show(tester, ctx, buddy: 'Sam');
    expect(
      find.text('Great workout with Sam. The streak keeps growing.'),
      findsOneWidget,
    );
    await _close(tester);

    await _show(tester, ctx, buddy: ' ');
    expect(
      find.text('Great workout with your buddy. The streak keeps growing.'),
      findsOneWidget,
    );
    await _close(tester);
  });

  testWidgets('neither card builds a confetti widget', (tester) async {
    final ctx = await _app(tester);
    for (final pair in [null, const CelebrationBuddy(id: 'b', streak: 7)]) {
      await _show(tester, ctx, pair: pair);
      await tester.pump(const Duration(seconds: 1));
      expect(
        find.byWidgetPredicate(
            (w) => w.runtimeType.toString().contains('Confetti')),
        findsNothing,
      );
      await _close(tester);
    }
  });

  testWidgets('the full show builds arcs and the equaliser',
      (tester) async {
    final ctx = await _app(tester);
    await _show(tester, ctx);
    expect(_arcs, findsOneWidget);
    expect(_equaliser, findsOneWidget);
    await _close(tester);
  });

  testWidgets('reduced motion builds no arcs or equaliser',
      (tester) async {
    final ctx = await _app(tester, reduce: true);
    await _show(tester, ctx);
    expect(_arcs, findsNothing);
    expect(_equaliser, findsNothing);
    // The drain bar is information and stays.
    expect(find.byKey(const ValueKey('celebration-drain')), findsOneWidget);
    await _close(tester);
  });

  testWidgets('reduced motion keeps Coach Max still: happy pose, no ticker, no sway or pulse',
      (tester) async {
    final ctx = await _app(tester, reduce: true);
    await _show(tester, ctx);
    final max = find.byType(AnimatedCoachMax);
    expect(max, findsOneWidget);
    final w = tester.widget<AnimatedCoachMax>(max);
    expect(w.mood, CoachMaxMood.happy);
    expect(w.speakerPulse, isFalse);
    expect(w.animate, isTrue); // still because of reduced motion, not a flag
    for (final at in [Duration.zero, const Duration(milliseconds: 1300)]) {
      await tester.pump(at);
      // No controller was created: his painter listens to a stopped animation.
      final painter = tester.widget<AnimatedBuilder>(
        find.descendant(of: max, matching: find.byType(AnimatedBuilder)),
      );
      expect(painter.listenable, isA<AlwaysStoppedAnimation<double>>());
      // No sway or pop: every transform above him is the identity.
      for (final t in tester.widgetList<Transform>(
        find.ancestor(of: max, matching: find.byType(Transform)),
      )) {
        expect(t.transform, Matrix4.identity());
      }
    }
    expect(_arcs, findsNothing);
    expect(_equaliser, findsNothing);
    await _close(tester);
  });

  testWidgets('the AI note shows the shared text with and without a buddy, last',
      (tester) async {
    final ctx = await _app(tester);
    for (final buddy in [null, 'Sam']) {
      await _show(tester, ctx, buddy: buddy);
      await tester.pump(const Duration(seconds: 3));
      expect(_note, findsOneWidget);
      expect(_fades(tester, _note), everyElement(1.0));
      // Last text in the card, so screen readers reach it last.
      final texts = tester.widgetList<Text>(find.byType(Text));
      expect(texts.last.data, kCoachMaxAiNote);
      await _close(tester);
    }
  });

  testWidgets('the AI note follows the details in, but is there at once under reduced motion',
      (tester) async {
    var ctx = await _app(tester);
    await _show(tester, ctx);
    await tester.pump(const Duration(milliseconds: 700));
    expect(_fades(tester, _note), contains(0.0));
    await _close(tester);

    ctx = await _app(tester, reduce: true);
    await _show(tester, ctx);
    expect(_note, findsOneWidget);
    // Once the card has faded in (0.6 s), nothing between it and the note fades.
    await tester.pump(const Duration(milliseconds: 700));
    expect(_fades(tester, _note), everyElement(1.0));
    await _close(tester);
  });

  testWidgets('at 1.3x text on a 412x915 screen the note clears the drain bar',
      (tester) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ctx = await _app(tester, textScale: 1.3);
    await _show(
      tester,
      ctx,
      type: 'Upper Body',
      duration: 95,
      buddy: 'Alexandra',
    );
    await tester.pump(const Duration(seconds: 3));
    expect(tester.takeException(), isNull);
    final note = tester.getRect(_note);
    final drain = tester.getRect(find.byKey(const ValueKey('celebration-drain')));
    expect(note.bottom, lessThan(drain.top));
    await _close(tester);
  });

  group('buddy variant', () {
    testWidgets(
      'two frames in each colour, a null colour falls back, an unknown avatar is the bear',
      (tester) async {
        final ctx = await _app(tester);
        await _show(tester, ctx, pair: _pair);
        await tester.pump(const Duration(seconds: 3));
        final fallback = AppColors.of(ctx).claySurfaceLight;

        final mine = _decoration(tester, 'me');
        expect((mine.border! as Border).top.color, fallback);
        expect(mine.boxShadow, isNull);
        final theirs = _decoration(tester, 'buddy');
        expect((theirs.border! as Border).top.color, _blue);
        expect((theirs.border! as Border).top.width, 3);
        expect(theirs.boxShadow!.single.color, _blue.withValues(alpha: 0.35));
        expect(theirs.boxShadow!.single.blurRadius, 14);
        expect(theirs.color, const BearRig().tint);

        final bear = const BearRig().painter(AvatarMood.happy, const RigPose());
        for (final who in ['me', 'buddy']) {
          final paint = tester.widget<CustomPaint>(_head(who));
          expect(paint.painter.runtimeType, bear.runtimeType, reason: who);
        }
        expect(find.byType(AnimatedCoachMax), findsNothing);
        await _close(tester);
      },
    );

    test(
      'the rig registry: Coach Max has his own, anything else is the bear',
      () {
        expect(rigFor('coach_max'), isA<CoachMaxRig>());
        for (final id in ['bear', 'wolf', 'avatar_1', null]) {
          expect(rigFor(id), isA<BearRig>(), reason: '$id');
        }
      },
    );

    testWidgets(
      'the badge shows the previous count, then the new one at 1.6 s',
      (tester) async {
        final ctx = await _app(tester);
        await _show(tester, ctx, pair: _pair);
        await tester.pump(const Duration(milliseconds: 1500));
        expect(_count(tester), '12');
        // The tick at 1.6 s, then its 250 ms cross-fade.
        await tester.pump(const Duration(milliseconds: 150));
        await tester.pump(const Duration(milliseconds: 300));
        expect(_count(tester), '13');
        expect(tester.widget<StreakBadge>(_flame).celebrate, isFalse);
        await _close(tester);
      },
    );

    testWidgets('equal counts do not tick; a milestone keeps the burst', (
      tester,
    ) async {
      final ctx = await _app(tester);
      await _show(
        tester,
        ctx,
        pair: const CelebrationBuddy(id: 'u2', streak: 13, streakBefore: 13),
      );
      expect(tester.widget<StreakBadge>(_flame).tickFrom, isNull);
      for (final at in [Duration.zero, const Duration(seconds: 2)]) {
        await tester.pump(at);
        expect(_count(tester), '13');
      }
      await _close(tester);

      await _show(
        tester,
        ctx,
        pair: const CelebrationBuddy(id: 'u2', streak: 7, streakBefore: 6),
      );
      final badge = tester.widget<StreakBadge>(_flame);
      expect((badge.tickFrom, badge.celebrate), (6, true));
      await tester.pump(const Duration(seconds: 3));
      await _close(tester);
    });

    testWidgets('missing streak data hides the number', (tester) async {
      final ctx = await _app(tester);
      await _show(tester, ctx, pair: const CelebrationBuddy(id: 'u2'));
      await tester.pump(const Duration(seconds: 3));
      expect(_flame, findsOneWidget);
      expect(_count(tester), isNull);
      final label = tester.widget<Semantics>(
        find.descendant(of: _flame, matching: find.byType(Semantics)).first,
      );
      expect(label.properties.label, 'Streak');
      await _close(tester);
    });

    testWidgets(
      'a Coach Max partner or no buddy is the solo card with the AI note; the buddy card has none',
      (tester) async {
        final ctx = await _app(tester);
        for (final pair in [
          null,
          const CelebrationBuddy(id: CoachMaxService.coachMaxId, streak: 4),
        ]) {
          await _show(tester, ctx, buddy: 'Sam', pair: pair);
          await tester.pump(const Duration(seconds: 3));
          expect(find.byType(AnimatedCoachMax), findsOneWidget);
          expect(_note, findsOneWidget);
          expect(_flame, findsNothing);
          expect(
            find.text('Great workout with Sam. The streak keeps growing.'),
            findsOneWidget,
          );
          await _close(tester);
        }

        await _show(tester, ctx, buddy: 'Sam', pair: _pair);
        await tester.pump(const Duration(seconds: 3));
        expect(_note, findsNothing);
        expect(
          find.text('You and your buddy kept the streak going.'),
          findsOneWidget,
        );
        expect(find.textContaining('Great workout with'), findsNothing);
        // Continue is still the last text, after the buddy line.
        expect(
          tester.widgetList<Text>(find.byType(Text)).last.data,
          'Continue',
        );
        await _close(tester);
      },
    );

    testWidgets(
      'reduced motion: the final count at once, painted once, no sparks',
      (tester) async {
        final ctx = await _app(tester, reduce: true);
        await _show(tester, ctx, pair: _pair);
        expect(_count(tester), '13');
        final badge = tester.widget<StreakBadge>(_flame);
        expect(badge.tickFrom, isNull);
        expect(badge.breathe, isNull);
        expect(_sparks, findsNothing);
        final first = {
          for (final who in ['me', 'buddy'])
            who: tester.widget<CustomPaint>(_head(who)).painter,
        };
        // Through the badge's beat and the hop: nothing rebuilds the heads.
        for (final at in [
          const Duration(milliseconds: 1700),
          const Duration(seconds: 1),
        ]) {
          await tester.pump(at);
          expect(_count(tester), '13');
          for (final who in first.keys) {
            expect(
              identical(
                tester.widget<CustomPaint>(_head(who)).painter,
                first[who],
              ),
              isTrue,
              reason: who,
            );
          }
        }
        expect(find.byKey(const ValueKey('celebration-drain')), findsOneWidget);
        await _close(tester);
      },
    );

    testWidgets(
      'at 1.3x text on a 412x915 screen Continue clears the drain bar',
      (tester) async {
        tester.view.physicalSize = const Size(412, 915);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final ctx = await _app(tester, textScale: 1.3);
        await _show(tester, ctx, type: 'Upper Body', duration: 95, pair: _pair);
        await tester.pump(const Duration(seconds: 3));
        expect(tester.takeException(), isNull);
        final button = tester.getRect(find.text('Continue'));
        final drain = tester.getRect(
          find.byKey(const ValueKey('celebration-drain')),
        );
        expect(button.bottom, lessThan(drain.top));
        await _close(tester);
      },
    );
  });

  group('buddy data at finish', () {
    Map<String, dynamic> card({
      String? other = 'u2',
      bool creator = true,
      bool ready = true,
      bool cancelled = false,
    }) => {
      'i_am_creator': creator,
      'other_person': other == null ? null : {'id': other},
      if (creator) ...{
        'buddy_ready': ready,
        'buddy_cancelled': cancelled,
      } else ...{
        'creator_ready': ready,
        'creator_cancelled': cancelled,
      },
    };

    test(
      'a buddy workout is a ready partner who has not left and is not Coach Max',
      () {
        expect(buddyWorkoutPartner(card()), 'u2');
        expect(buddyWorkoutPartner(card(creator: false)), 'u2');
        expect(buddyWorkoutPartner(card(other: null)), isNull);
        expect(
          buddyWorkoutPartner(card(other: CoachMaxService.coachMaxId)),
          isNull,
        );
        expect(buddyWorkoutPartner(card(ready: false)), isNull);
        expect(buddyWorkoutPartner(card(cancelled: true)), isNull);
        // My own flags never count for the partner.
        expect(
          buddyWorkoutPartner({
            'i_am_creator': true,
            'other_person': {'id': 'u2'},
            'creator_ready': true,
          }),
          isNull,
        );
      },
    );

    test(
      'the streak comes from the finish result by streak id and ticks only when it moved up',
      () {
        const me = Person(avatarId: 'bear', ring: Color(0xFFFF6F61));
        const buddy = Person(avatarId: 'bear', ring: _blue);
        FinishBuddy b([PairStreak? pair = (streakId: 's1', streak: 12)]) =>
            (id: 'u2', me: me, buddy: buddy, pair: pair);
        Map<String, dynamic> res(
          int n, {
          bool updated = true,
          String id = 's1',
        }) => {
          'teams': [
            {'streak_id': 'other', 'updated': true, 'new_streak': 99},
            {'streak_id': id, 'updated': updated, 'new_streak': n},
          ],
        };
        (int?, int?) streak(FinishBuddy f, Map<String, dynamic> r) {
          final c = celebrationBuddy(f, r);
          return (c.streak, c.streakBefore);
        }

        expect(streak(b(), res(13)), (13, 12));
        expect(streak(b(), res(13, updated: false)), (13, null));
        expect(streak(b(), res(1)), (1, null)); // a reset never ticks down
        expect(streak(b(), res(13, id: 'gone')), (null, null));
        expect(streak(b(null), res(13)), (null, null));
        expect(streak(b(), const {}), (null, null));

        final c = celebrationBuddy(b(), res(13));
        expect((c.id, c.myColour, c.colour), ('u2', me.ring, buddy.ring));
      },
    );
  });
}
