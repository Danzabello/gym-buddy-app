import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/pages/finish_flow.dart';
import 'package:gym_buddy_app/services/coach_max_service.dart';
import 'package:gym_buddy_app/services/team_streak_service.dart';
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
  int? streak,
  int? before,
}) async {
  final done = WorkoutCelebration.show(
    ctx,
    workoutType: type,
    duration: duration,
    buddyName: buddy,
    buddy: pair,
    streak: streak,
    streakBefore: before,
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
/// Coach Max's top below the card's top edge (the Stack holding the drain).
double _maxBelowCardTop(WidgetTester t) =>
    t.getRect(find.byType(AnimatedCoachMax)).top -
    t
        .getRect(
          find
              .ancestor(
                of: find.byKey(const ValueKey('celebration-drain')),
                matching: find.byType(Stack),
              )
              .first,
        )
        .top;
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

  group('streak flame', () {
    dynamic painter(WidgetTester t) => t
        .widget<CustomPaint>(
          find.descendant(
            of: find.byType(AnimatedCoachMax),
            matching: find.byType(CustomPaint),
          ),
        )
        .painter;

    for (final (day, headline) in [
      (7, 'One week!'),
      (30, 'One month!'),
      (100, '100 days!'),
    ]) {
      testWidgets(
        'day $day moved: "$headline" and "$day day streak unlocked"',
        (tester) async {
          final ctx = await _app(tester);
          await _show(tester, ctx, streak: day, before: day - 1);
          await tester.pump(const Duration(seconds: 3));
          expect(find.textContaining(headline), findsOneWidget);
          expect(find.text('$day day streak unlocked'), findsOneWidget);
          expect(find.textContaining('Awesome Work'), findsNothing);
          expect(
            (painter(tester).streak, painter(tester).previousStreak),
            (day, day - 1),
          );
          expect(painter(tester).milestone, isTrue);
          await _close(tester);
        },
      );
    }

    for (final (label, streak, before) in [
      ('an ordinary day', 12, 11),
      ('day 7 not moved', 7, 7),
      ('day 7, no previous', 7, null),
    ]) {
      testWidgets('$label keeps the tier headline and Workout completed', (
        tester,
      ) async {
        final ctx = await _app(tester);
        await _show(tester, ctx, streak: streak, before: before);
        await tester.pump(const Duration(seconds: 3));
        expect(find.textContaining('Awesome Work'), findsOneWidget);
        expect(find.text('Workout completed'), findsOneWidget);
        expect(find.textContaining('unlocked'), findsNothing);
        expect(painter(tester).streak, streak);
        // Ticks only from the server's count when it rose; else no previous,
        // never a made-up one. No milestone burst without a real rise.
        expect(
          painter(tester).previousStreak,
          before != null && streak > before ? before : null,
        );
        expect(painter(tester).milestone, isFalse);
        await _close(tester);
      });
    }

    // Measured still (remove animations: same layout, no sway or pop).
    testWidgets('no streak: no badge and no extra room', (tester) async {
      final ctx = await _app(tester, reduce: true);
      await _show(tester, ctx);
      await tester.pump(const Duration(seconds: 3));
      expect(painter(tester).streak, isNull);
      expect(_maxBelowCardTop(tester), 26);
      await _close(tester);

      await _show(tester, ctx, streak: 12, before: 11);
      await tester.pump(const Duration(seconds: 3));
      expect(_maxBelowCardTop(tester), 26 + 46, reason: 'room for the flare');
      await _close(tester);
    });

    testWidgets('remove animations: milestone copy, final number, no tick', (
      tester,
    ) async {
      final ctx = await _app(tester, reduce: true);
      await _show(tester, ctx, streak: 30, before: 29);
      await tester.pump(const Duration(seconds: 3));
      expect(find.textContaining('One month!'), findsOneWidget);
      expect(
        (painter(tester).streak, painter(tester).previousStreak),
        (30, null),
      );
      await _close(tester);
    });

    testWidgets('the buddy card ignores the solo streak', (tester) async {
      final ctx = await _app(tester);
      await _show(tester, ctx, pair: _pair, streak: 7, before: 6);
      await tester.pump(const Duration(seconds: 3));
      expect(find.byType(AnimatedCoachMax), findsNothing);
      expect(find.textContaining('One week!'), findsNothing);
      await _close(tester);
    });

    for (final size in const [Size(320, 568), Size(360, 640)]) {
      for (final reduce in [false, true]) {
        testWidgets(
          'text at 2.0x on $size (reduce: $reduce): no overflow, flame room intact, Continue reachable',
          (tester) async {
            tester.view.physicalSize = size;
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.reset);
            final ctx = await _app(tester, textScale: 2.0, reduce: reduce);
            final done = (await _show(
              tester,
              ctx,
              type: 'Upper Body',
              duration: 95,
              buddy: 'Alexandra',
              streak: 100,
              before: 99,
            )).done;
            await tester.pump(const Duration(seconds: 3));
            expect(tester.takeException(), isNull);
            // 26 px padding + 46 px room above Coach Max, inside the card,
            // measured still (the sway rotates the box).
            if (reduce) expect(_maxBelowCardTop(tester), 26 + 46);
            await tester.ensureVisible(find.text('Continue'));
            await tester.pump();
            expect(
              tester.getRect(find.text('Continue')).bottom,
              lessThanOrEqualTo(size.height),
            );
            await tester.tap(find.text('Continue'));
            await _fadeOut(tester);
            await done;
            expect(WorkoutCelebration.isShowing, isFalse);
          },
        );
      }
    }
  });

  testWidgets(
    'shown twice the same day: the first ticks and flares, the second (no rise) holds its number and flares',
    (tester) async {
      final ctx = await _app(tester);
      dynamic p() => tester
          .widget<CustomPaint>(
            find.descendant(
              of: find.byType(AnimatedCoachMax),
              matching: find.byType(CustomPaint),
            ),
          )
          .painter;
      // The first check-in moves the streak; a later finish the same day
      // does not (the server says updated: false), so no count before.
      final first = longestStreak({
        'teams': [
          {'streak_id': 'a', 'updated': true, 'new_streak': 8},
        ],
      }, {'a': 7});
      final second = longestStreak({
        'teams': [
          {'streak_id': 'a', 'updated': false, 'new_streak': 8},
        ],
      }, {'a': 8});
      for (final flame in [first, second]) {
        final rose = identical(flame, first);
        final done = (await _show(
          tester,
          ctx,
          streak: flame.streak,
          before: flame.before,
        )).done;
        await tester.pump(const Duration(milliseconds: 100));
        final opening = streakFlameAt(p().t, p().streak, p().previousStreak);
        expect(opening.number, rose ? 7 : 8, reason: 'first frame, $flame');
        await tester.pump(const Duration(milliseconds: 2100));
        final rolling = streakFlameAt(p().t, p().streak, p().previousStreak);
        expect(
          (rolling.number, rolling.old),
          rose ? (8, 7) : (8, null),
          reason: rose ? 'tick, $flame' : 'no tick, $flame',
        );
        await tester.pump(const Duration(milliseconds: 500));
        final flare = streakFlameAt(p().t, p().streak, p().previousStreak);
        expect(flare.scale, greaterThan(1.2), reason: 'flare, $flame');
        expect(flare.burst, greaterThan(0), reason: 'sparks, $flame');
        expect(p().milestone, isFalse);
        await tester.pump(kCelebrationStay);
        await _fadeOut(tester);
        await done;
      }
    },
  );

  testWidgets('a no-rise card never shows a number below the streak, at any frame', (
    tester,
  ) async {
    final ctx = await _app(tester);
    dynamic p() => tester
        .widget<CustomPaint>(
          find.descendant(
            of: find.byType(AnimatedCoachMax),
            matching: find.byType(CustomPaint),
          ),
        )
        .painter;
    for (final before in [null, 13, 14]) {
      final done = (await _show(tester, ctx, streak: 13, before: before)).done;
      var flared = false;
      for (var ms = 0; ms < kCelebrationStay.inMilliseconds; ms += 50) {
        await tester.pump(const Duration(milliseconds: 50));
        expect(p().previousStreak, isNull, reason: 'before $before');
        final f = streakFlameAt(p().t, p().streak, p().previousStreak);
        expect((f.number, f.old), (13, null), reason: 'before $before at $ms ms');
        flared |= f.scale > 1.2 && f.burst > 0;
      }
      expect(flared, isTrue, reason: 'before $before');
      await _fadeOut(tester);
      await done;
    }
  });

  group('longest streak for the flame', () {
    Map<String, dynamic> res(List<Map<String, dynamic>> teams) => {
      'teams': teams,
    };

    test('the longest team, its count before only when updated', () {
      final r = res([
        {'streak_id': 'a', 'updated': true, 'new_streak': 8},
        {'streak_id': 'b', 'updated': true, 'new_streak': 3},
      ]);
      expect(longestStreak(r, {'a': 7, 'b': 2}), (streak: 8, before: 7));
      expect(longestStreak(r, null), (streak: 8, before: null));
      expect(longestStreak(r, {'b': 2}), (streak: 8, before: null));
    });

    test('a longest team this check-in did not update shows statically', () {
      final r = res([
        {'streak_id': 'a', 'updated': false, 'new_streak': 20},
        {'streak_id': 'b', 'updated': true, 'new_streak': 6},
      ]);
      expect(longestStreak(r, {'a': 20, 'b': 5}), (streak: 20, before: null));
    });

    test('a tie goes to the updated team', () {
      final r = res([
        {'streak_id': 'a', 'updated': false, 'new_streak': 7},
        {'streak_id': 'b', 'updated': true, 'new_streak': 7},
      ]);
      expect(longestStreak(r, {'a': 7, 'b': 6}), (streak: 7, before: 6));
    });

    test('no teams: nothing', () {
      expect(longestStreak(res([]), {}), (streak: null, before: null));
      expect(longestStreak({}, null), (streak: null, before: null));
    });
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
