import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/workout_checkin_sheet.dart';

// p2e-finish-pulse: at the goal, Finish glows three times and settles, and
// the ring flashes once. Once per open; a tap ends it; Remove animations
// shows a still outline and a "Goal reached" label instead.
void main() {
  final skin = AppTheme.fromAccent(AccentPalette.emeraldInk);
  var finishes = 0;

  // Frame by frame: a ticker counts from its first frame, so one long pump
  // would leave a controller started inside it at 0.
  Future<void> frames(WidgetTester t, Duration d) async {
    for (var ms = 0; ms < d.inMilliseconds; ms += 16) {
      await t.pump(const Duration(milliseconds: 16));
    }
  }

  Future<ValueNotifier<Duration?>> pumpSheet(
    WidgetTester t, {
    required Duration elapsed,
    bool reduce = false,
    double text = 1,
    Duration settle = const Duration(milliseconds: 700),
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
            data: MediaQuery.of(context).copyWith(
              disableAnimations: reduce,
              textScaler: TextScaler.linear(text),
            ),
            child: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: CheckInSheetView(
                  elapsed: e,
                  goalMinutes: 30,
                  seed: 0,
                  workoutType: 'Cardio',
                  streak: 4,
                  streakAtGoal: 5,
                  onFinish: () => finishes++,
                  onCancel: () {},
                  now: DateTime.now,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await frames(t, settle);
    return e;
  }

  final glow = find.byKey(const ValueKey('checkin-glow'));
  final outline = find.byKey(const ValueKey('checkin-outline'));
  final burst = find.byKey(const ValueKey('checkin-burst'));

  double glowOpacity(WidgetTester t) {
    final o = find.descendant(of: glow, matching: find.byType(Opacity));
    return o.evaluate().isEmpty ? 0 : t.widget<Opacity>(o).opacity;
  }

  // The ring flash's progress (0 idle, between 0 and 1 while it plays).
  double flash(WidgetTester t) =>
      (t.widget<CustomPaint>(burst).painter! as dynamic).flash.value as double;

  test('three glows over the pulse, then a still halo', () {
    var restarts = 0;
    var last = 0.0;
    for (var i = 1; i <= 1000; i++) {
      final o = finishGlowAt(i / 1000).opacity;
      if (o - last > 0.2) restarts++;
      last = o;
    }
    expect(restarts, kFinishPulses);
    expect(finishGlowAt(1).opacity, kFinishRestOpacity);
    expect(finishGlowAt(0).opacity, 0);
  });

  testWidgets(
    'opened past the goal (auto-open): the pulse and the ring flash start',
    (t) async {
      await pumpSheet(t, elapsed: const Duration(minutes: 35));
      // The ring drew in over 600 ms; the pulse started then.
      expect(glowOpacity(t), greaterThan(0.3));
      expect(flash(t), allOf(greaterThan(0), lessThan(1)));
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('before the goal: no pulse, no flash; it starts at the goal', (
    t,
  ) async {
    final e = await pumpSheet(t, elapsed: const Duration(minutes: 10));
    expect(glow, findsNothing);
    expect(burst, findsNothing);
    await t.pump(const Duration(seconds: 3));
    expect(glow, findsNothing);

    e.value = const Duration(minutes: 29, seconds: 59);
    await frames(t, const Duration(seconds: 1));
    expect(glow, findsNothing);

    e.value = const Duration(minutes: 30);
    await t.pump();
    await frames(t, const Duration(milliseconds: 48));
    expect(glowOpacity(t), greaterThan(0.3));
    expect(flash(t), allOf(greaterThan(0), lessThan(1)));
  });

  testWidgets('reached while open: three pulses, then steady; once per open', (
    t,
  ) async {
    final e = await pumpSheet(
      t,
      elapsed: const Duration(minutes: 29, seconds: 59),
    );
    e.value = const Duration(minutes: 30);
    await t.pump();
    var restarts = 0;
    var last = 0.0;
    for (var ms = 0; ms <= kFinishPulse.inMilliseconds + 100; ms += 16) {
      final o = glowOpacity(t);
      if (o - last > 0.2) restarts++;
      last = o;
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(restarts, kFinishPulses);
    expect(glowOpacity(t), kFinishRestOpacity);
    expect(flash(t), 1, reason: 'the flash played once and is done');

    // Later ticks in the same open never replay it.
    for (final m in [31, 32, 40]) {
      e.value = Duration(minutes: m);
      await frames(t, const Duration(milliseconds: 300));
      expect(glowOpacity(t), kFinishRestOpacity);
      expect(flash(t), 1);
    }

    // A new open plays it again.
    await t.pumpWidget(const SizedBox());
    await pumpSheet(t, elapsed: const Duration(minutes: 40));
    expect(glowOpacity(t), greaterThan(0.3));
    expect(flash(t), allOf(greaterThan(0), lessThan(1)));
  });

  testWidgets('a tap on Finish stops the pulse and clears the halo', (t) async {
    finishes = 0;
    await pumpSheet(t, elapsed: const Duration(minutes: 35));
    await frames(t, const Duration(milliseconds: 300));
    expect(glowOpacity(t), greaterThan(0));
    final before = t.getRect(find.byType(InkWell).last);
    await t.tap(find.text('Finish workout'));
    await t.pump();
    expect(finishes, 1);
    expect(glowOpacity(t), 0);
    expect(flash(t), 0);
    await frames(t, kFinishPulse);
    expect(glowOpacity(t), 0, reason: 'it does not come back in this open');
    expect(
      t.getRect(find.byType(InkWell).last),
      before,
      reason: 'the glow never moves the button',
    );
  });

  testWidgets('a tap during the ring draw-in: the pulse never starts', (t) async {
    finishes = 0;
    await pumpSheet(
      t,
      elapsed: const Duration(minutes: 35),
      settle: const Duration(milliseconds: 100),
    );
    expect(glowOpacity(t), 0, reason: 'still drawing the ring in');
    await t.tap(find.text('Finish workout'));
    await frames(t, const Duration(seconds: 1));
    expect(finishes, 1);
    expect(glowOpacity(t), 0);
    expect(flash(t), 0);
  });

  testWidgets('Remove animations turned on mid-pulse snaps it; off again does not replay',
      (t) async {
    await pumpSheet(t, elapsed: const Duration(minutes: 35));
    expect(glowOpacity(t), greaterThan(0.3));
    await pumpSheet(
      t,
      elapsed: const Duration(minutes: 35),
      reduce: true,
      settle: const Duration(milliseconds: 32),
    );
    expect(outline, findsOneWidget);
    expect(find.text('Goal reached'), findsOneWidget);
    expect(glow, findsNothing);
    await pumpSheet(
      t,
      elapsed: const Duration(minutes: 36),
      settle: const Duration(milliseconds: 500),
    );
    expect(outline, findsNothing);
    expect(glowOpacity(t), kFinishRestOpacity, reason: 'the steady halo, no replay');
    expect(flash(t), 1);
  });

  testWidgets('Remove animations: outline and label, nothing ticks', (t) async {
    final e = await pumpSheet(
      t,
      elapsed: const Duration(minutes: 29, seconds: 59),
      reduce: true,
    );
    expect(outline, findsNothing);
    expect(find.text('Goal reached'), findsNothing);
    final tickers = t.binding.transientCallbackCount;

    e.value = const Duration(minutes: 30);
    await t.pump();
    await t.pump(const Duration(milliseconds: 16));
    expect(outline, findsOneWidget);
    expect(find.text('Goal reached'), findsOneWidget);
    expect(glow, findsNothing);
    expect(burst, findsNothing, reason: 'no ring flash');
    expect(
      t.binding.transientCallbackCount,
      tickers,
      reason: 'no new controller runs (only Coach Max floats)',
    );
    final o = t.widget<DecoratedBox>(outline).decoration as BoxDecoration;
    expect(
      o.border!.top.color,
      AppColors.fromAccent(AccentPalette.emeraldInk).streakOrange,
    );
  });

  testWidgets('Remove animations, opened past the goal: same, from the start', (
    t,
  ) async {
    await pumpSheet(t, elapsed: const Duration(minutes: 35), reduce: true);
    expect(outline, findsOneWidget);
    expect(find.text('Goal reached'), findsOneWidget);
    expect(glow, findsNothing);
    expect(burst, findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('at the largest text size the glow stays inside the sheet', (
    t,
  ) async {
    await pumpSheet(t, elapsed: const Duration(minutes: 35), text: 3);
    expect(t.takeException(), isNull, reason: 'the sheet scrolls, no overflow');
    final button = t.getRect(
      find.ancestor(
        of: find.text('Finish workout'),
        matching: find.byType(InkWell),
      ),
    );
    final sheet = t.getRect(find.byType(CheckInSheetView));
    final reach = button.inflate(kFinishGlowSpread + kFinishGlowBlur);
    expect(reach.left, greaterThanOrEqualTo(sheet.left));
    expect(reach.right, lessThanOrEqualTo(sheet.right));
    // The scroll area clips at its edges: the glow stays inside it too.
    final view = t.getRect(find.byType(Scrollable));
    expect(reach.top, greaterThanOrEqualTo(view.top));
    expect(reach.bottom, lessThanOrEqualTo(view.bottom));
    expect(reach.left, greaterThanOrEqualTo(view.left));
    expect(reach.right, lessThanOrEqualTo(view.right));
  });
}
