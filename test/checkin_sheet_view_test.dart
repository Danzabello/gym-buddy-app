import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/workout_checkin_sheet.dart';

// The sheet's look, driven by a fake session clock (the elapsed notifier).
// Looping effects run forever, so these pump fixed durations, never settle.
void main() {
  final skin = AppTheme.fromAccent(AccentPalette.emeraldInk);
  final c = AppColors.fromAccent(AccentPalette.emeraldInk);

  Future<ValueNotifier<Duration?>> pumpSheet(
    WidgetTester t, {
    required Duration? elapsed,
    bool reduce = false,
    int seed = 0,
  }) async {
    t.view.physicalSize = const Size(412 * 3, 915 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final e = ValueNotifier<Duration?>(elapsed);
    addTearDown(e.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: skin,
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
            child: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: CheckInSheetView(
                  elapsed: e,
                  goalMinutes: 30,
                  seed: seed,
                  workoutType: 'Cardio',
                  streak: 4,
                  streakAtGoal: 5,
                  onFinish: () {},
                  onCancel: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 700));
    return e;
  }

  Color ringColor(WidgetTester t) =>
      (t
                  .widget<CustomPaint>(
                    find.byKey(const ValueKey('checkin-ring')),
                  )
                  .painter!
              as CheckInRingPainter)
          .progressColor;

  InkWell finish(WidgetTester t) => t.widget<InkWell>(
    find.ancestor(
      of: find.text('Finish workout'),
      matching: find.byType(InkWell),
    ),
  );

  final burst = find.byKey(const ValueKey('checkin-burst'));
  final glow = find.byKey(const ValueKey('checkin-glow'));

  testWidgets('in progress: goal caption, warn ring, Finish locked', (t) async {
    await pumpSheet(t, elapsed: const Duration(minutes: 10, seconds: 5));
    expect(find.text('of 30 min goal'), findsOneWidget);
    expect(find.text('10'), findsOneWidget);
    expect(find.text(kCoachMaxAiNote), findsOneWidget);
    expect(find.text('05'), findsOneWidget);
    expect(find.text('CARDIO'), findsOneWidget);
    expect(ringColor(t), c.warn);
    expect(find.text('4'), findsOneWidget);
    expect(find.text('Coins'), findsOneWidget);
    expect(find.text('on finish'), findsOneWidget);
    expect(finish(t).onTap, isNull);
    expect(burst, findsNothing);
    expect(glow, findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('opened past the goal: goal state, success ring, Finish open', (
    t,
  ) async {
    await pumpSheet(t, elapsed: const Duration(minutes: 35));
    expect(find.text('goal reached'), findsOneWidget);
    expect(find.text(kCoachMaxAiNote), findsOneWidget);
    expect(ringColor(t), c.success);
    expect(find.text('5'), findsOneWidget);
    expect(finish(t).onTap, isNotNull);
    expect(t.takeException(), isNull);
  });

  testWidgets('Finish uses readableForeground on the CTA fill', (t) async {
    await pumpSheet(t, elapsed: const Duration(minutes: 31));
    final ink = c.readableForeground(c.streakOrange);
    expect(t.widget<Text>(find.text('Finish workout')).style!.color, ink);
    expect(t.widget<Icon>(find.byIcon(Icons.flag_rounded)).color, ink);
    final fill = t.widget<Material>(
      find
          .ancestor(
            of: find.text('Finish workout'),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(fill.color, c.streakOrange);
  });

  testWidgets('goal moment while open: burst, glow, ring turns success', (
    t,
  ) async {
    final e = await pumpSheet(
      t,
      elapsed: const Duration(minutes: 29, seconds: 59),
    );
    expect(ringColor(t), c.warn);
    e.value = const Duration(minutes: 30);
    await t.pump();
    expect(burst, findsOneWidget);
    expect(glow, findsOneWidget);
    expect(find.text('goal reached'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 1500));
    expect(ringColor(t), c.success);
    expect(find.text('5'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('reduced motion: no burst, pulse or glow; goal state at once', (
    t,
  ) async {
    final e = await pumpSheet(
      t,
      elapsed: const Duration(minutes: 29, seconds: 59),
      reduce: true,
    );
    e.value = const Duration(minutes: 30);
    await t.pump();
    expect(burst, findsNothing);
    expect(glow, findsNothing);
    expect(ringColor(t), c.success);
    expect(find.text(kCoachMaxAiNote), findsOneWidget);
    expect(find.text('goal reached'), findsOneWidget);
  });

  testWidgets('a second tick rebuilds only the timer', (t) async {
    final e = await pumpSheet(t, elapsed: const Duration(minutes: 3));
    final before = t.widget<Text>(find.text('of 30 min goal'));
    e.value = const Duration(minutes: 3, seconds: 1);
    await t.pump();
    expect(find.text('01'), findsOneWidget);
    // Same widget instance: the sheet around the timer did not rebuild.
    expect(
      identical(t.widget<Text>(find.text('of 30 min goal')), before),
      isTrue,
    );
  });

  testWidgets('Coach Max lines follow the session clock, not wall time', (
    t,
  ) async {
    String line(Duration d) => coachLineAt(d, goalMinutes: 30, seed: 4);
    // Build the change, run the 250 ms swap, drop the outgoing line.
    Future<void> swap() async {
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.pump();
    }

    final e = await pumpSheet(t, elapsed: Duration.zero, seed: 4);
    expect(find.text(line(Duration.zero)), findsOneWidget);

    // A long wall-clock wait with the session clock still: same line.
    await t.pump(const Duration(minutes: 10));
    expect(find.text(line(Duration.zero)), findsOneWidget);

    e.value = const Duration(minutes: 6, seconds: 59);
    await swap();
    expect(find.text(line(Duration.zero)), findsOneWidget);

    e.value = coachLineInterval;
    await swap();
    expect(line(coachLineInterval), isNot(line(Duration.zero)));
    expect(find.text(line(coachLineInterval)), findsOneWidget);
    expect(find.text(line(Duration.zero)), findsNothing);

    // The goal swaps to the after-goal lines at once.
    e.value = const Duration(minutes: 30);
    await swap();
    expect(find.text(line(const Duration(minutes: 30))), findsOneWidget);
    expect(kCoachLinesAfter, contains(line(const Duration(minutes: 30))));
  });

  testWidgets('the AI note is last, under Cancel Workout, at full strength', (
    t,
  ) async {
    final semantics = t.ensureSemantics();
    await pumpSheet(t, elapsed: const Duration(minutes: 10));
    final note = find.text(kCoachMaxAiNote);
    expect(
      t.getRect(note).top,
      greaterThan(t.getRect(find.text('Cancel Workout')).bottom),
    );
    final texts = find.descendant(
      of: find.byType(CheckInSheetView),
      matching: find.byType(Text),
    );
    expect((texts.evaluate().last.widget as Text).data, kCoachMaxAiNote);
    final style = t.widget<Text>(note).style!;
    expect(style.color, c.subtleText);
    expect(style.fontSize, 10.5);
    expect(style.fontWeight, FontWeight.w700);
    for (final fade in [Opacity, FadeTransition, AnimatedBuilder]) {
      expect(
        find
            .ancestor(of: note, matching: find.byType(fade))
            .evaluate()
            .where(
              (e) => find
                  .ancestor(
                    of: find.byWidget(e.widget),
                    matching: find.byType(CheckInSheetView),
                  )
                  .evaluate()
                  .isNotEmpty,
            ),
        isEmpty,
        reason: '$fade above the note',
      );
    }
    expect(t.getSemantics(note).label, kCoachMaxAiNote);
    semantics.dispose();
  });
}
