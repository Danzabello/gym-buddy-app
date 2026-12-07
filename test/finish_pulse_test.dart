import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/workout_checkin_sheet.dart';

// p2e-finish-loop: at the goal, Finish ripples until it is tapped, the sheet
// goes or the app leaves the foreground, and the ring flashes once per open.
// Remove animations shows a still outline and a "Goal reached" label instead.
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

  // The loop's position, or null when nothing is being drawn.
  double? phase(WidgetTester t) {
    if (glow.evaluate().isEmpty) return null;
    final p = t.widget<CustomPaint>(glow).painter! as FinishPulsePainter;
    return p.phase.isAnimating ? p.phase.value : null;
  }

  void lifecycle(WidgetTester t, AppLifecycleState s) =>
      t.binding.handleAppLifecycleStateChanged(s);

  // The ring flash's progress (0 idle, between 0 and 1 while it plays).
  double flash(WidgetTester t) =>
      (t.widget<CustomPaint>(burst).painter! as dynamic).flash.value as double;

  testWidgets('opened past the goal: ripples at once, ring flash after the '
      'draw-in', (t) async {
    await pumpSheet(
      t,
      elapsed: const Duration(minutes: 35),
      settle: const Duration(milliseconds: 48),
    );
    expect(phase(t), lessThan(0.05));
    expect(flash(t), 0);
    await frames(t, const Duration(milliseconds: 700));
    expect(flash(t), allOf(greaterThan(0), lessThan(1)));
    expect(t.takeException(), isNull);
  });

  testWidgets('before the goal: no pulse, no flash; both start at the goal', (
    t,
  ) async {
    final e = await pumpSheet(t, elapsed: const Duration(minutes: 10));
    expect(glow, findsNothing);
    expect(burst, findsNothing);

    e.value = const Duration(minutes: 29, seconds: 59);
    await frames(t, const Duration(seconds: 3));
    expect(glow, findsNothing);

    e.value = const Duration(minutes: 30);
    await t.pump();
    await frames(t, const Duration(milliseconds: 48));
    expect(phase(t), lessThan(0.05));
    expect(flash(t), allOf(greaterThan(0), lessThan(1)));
  });

  testWidgets('still running after 10 s; the flash played once', (t) async {
    final e = await pumpSheet(t, elapsed: const Duration(minutes: 35));
    await frames(t, const Duration(seconds: 10));
    final a = phase(t);
    expect(a, isNotNull);
    // A later minute neither stops nor restarts it.
    e.value = const Duration(minutes: 36);
    await frames(t, const Duration(milliseconds: 160));
    expect((phase(t)! - a!) % 1, closeTo(0.08, 0.01));
    expect(flash(t), 1);
  });

  testWidgets('close stops it; each open starts from the first frame', (
    t,
  ) async {
    await pumpSheet(t, elapsed: const Duration(minutes: 35));
    expect(phase(t), greaterThan(0.2));
    await t.pumpWidget(const SizedBox());
    expect(t.binding.transientCallbackCount, 0);
    await pumpSheet(
      t,
      elapsed: const Duration(minutes: 40),
      settle: const Duration(milliseconds: 16),
    );
    expect(phase(t), lessThan(0.02));
  });

  testWidgets('leaving the foreground stops it; resumed starts from 0', (
    t,
  ) async {
    addTearDown(() => lifecycle(t, AppLifecycleState.resumed));
    await pumpSheet(t, elapsed: const Duration(minutes: 35));
    for (final away in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      lifecycle(t, away);
      expect(phase(t), isNull, reason: '$away');
    }
    lifecycle(t, AppLifecycleState.resumed);
    await t.pump();
    expect(phase(t), 0);
    await frames(t, const Duration(milliseconds: 160));
    expect(phase(t), greaterThan(0));
  });

  testWidgets('a tap on Finish stops the pulse and the flash', (t) async {
    addTearDown(() => lifecycle(t, AppLifecycleState.resumed));
    finishes = 0;
    final e = await pumpSheet(t, elapsed: const Duration(minutes: 35));
    expect(phase(t), isNotNull);
    final before = t.getRect(find.byType(InkWell).last);
    await t.tap(find.text('Finish workout'));
    await t.pump();
    expect(finishes, 1);
    expect(phase(t), isNull);
    expect(flash(t), 0);
    e.value = const Duration(minutes: 36);
    await frames(t, kFinishPulse);
    expect(phase(t), isNull, reason: 'a later minute does not restart it');
    expect(t.getRect(find.byType(InkWell).last), before);

    // The sheet is still up after leaving and coming back: it calls again.
    lifecycle(t, AppLifecycleState.paused);
    lifecycle(t, AppLifecycleState.resumed);
    await t.pump();
    expect(phase(t), 0);
  });

  testWidgets('Remove animations turned on mid-pulse stops it; off restarts', (
    t,
  ) async {
    await pumpSheet(t, elapsed: const Duration(minutes: 35));
    expect(phase(t), isNotNull);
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
      settle: const Duration(milliseconds: 160),
    );
    expect(outline, findsNothing);
    expect(phase(t), lessThan(0.1));
    expect(flash(t), 1, reason: 'the flash does not replay');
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

  testWidgets('at the largest text size the ripples stay inside the sheet', (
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
    final reach = button.inflate(kFinishRipple);
    expect(reach.left, greaterThanOrEqualTo(sheet.left));
    expect(reach.right, lessThanOrEqualTo(sheet.right));
    // The scroll area clips at its edges: they stay inside it too.
    final view = t.getRect(find.byType(Scrollable));
    expect(reach.top, greaterThanOrEqualTo(view.top));
    expect(reach.bottom, lessThanOrEqualTo(view.bottom));
    expect(reach.left, greaterThanOrEqualTo(view.left));
    expect(reach.right, lessThanOrEqualTo(view.right));
  });
}
