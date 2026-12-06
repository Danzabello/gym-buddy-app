import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/workout_checkin_sheet.dart';

// The check-in sheet at large text: it scrolls when it does not fit, Finish
// stays on screen, and at 1x it is pixel for pixel what it was before.
// The 1x goldens were recorded from the sheet before it could scroll (52ff04d).
void main() {
  final skin = AppTheme.fromAccent(AccentPalette.emeraldInk);
  var finishes = 0;
  var cancels = 0;

  Future<List<String>> pumpSheet(
    WidgetTester t, {
    required Size size,
    double text = 1,
    Duration elapsed = const Duration(minutes: 35),
    bool reduce = false,
  }) async {
    t.view.physicalSize = size * 3;
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final e = ValueNotifier<Duration?>(elapsed);
    addTearDown(e.dispose);
    final overflows = <String>[];
    final old = FlutterError.onError;
    FlutterError.onError = (d) => overflows.add(d.exceptionAsString());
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
                  onCancel: () => cancels++,
                  now: DateTime.now,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 44; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
    FlutterError.onError = old;
    return overflows;
  }

  const normal = Size(412, 915);

  // The sheet loops forever (Coach Max floats), so settle a fling by time.
  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 90; i++) {
      await t.pump(const Duration(milliseconds: 16));
    }
  }

  group('1x on a normal phone is unchanged', () {
    for (final (name, elapsed, reduce) in [
      ('in_progress', const Duration(minutes: 10), false),
      ('goal', const Duration(minutes: 35), false),
      ('goal_reduce', const Duration(minutes: 35), true),
    ]) {
      testWidgets(name, (t) async {
        await pumpSheet(t, size: normal, elapsed: elapsed, reduce: reduce);
        await expectLater(
          find.byType(CheckInSheetView),
          matchesGoldenFile('goldens/checkin_sheet_1x_$name.png'),
        );
      });
    }
  });

  final finishButton = find.ancestor(
    of: find.text('Finish workout'),
    matching: find.byType(InkWell),
  );
  final band = find.byKey(const ValueKey('checkin-finish-band'));

  testWidgets('1x on a normal phone: nothing to scroll, Finish in its place',
      (t) async {
    for (final reduce in [false, true]) {
      final errors = await pumpSheet(t, size: normal, reduce: reduce);
      expect(errors, isEmpty);
      for (final s in t.stateList<ScrollableState>(find.byType(Scrollable))) {
        expect(s.position.maxScrollExtent, 0);
      }
      expect(band, findsNothing);
    }
  });

  for (final size in [const Size(320, 568), normal]) {
    for (final text in [2.0, 3.0]) {
      final label = '${size.width.toInt()} x ${size.height.toInt()} at ${text}x';

      testWidgets('$label: no overflow, Finish on screen and tappable', (t) async {
        final errors = await pumpSheet(t, size: size, text: text);
        expect(errors, isEmpty);
        final view = t.getRect(find.byType(Scrollable));
        void onScreen() {
          final b = t.getRect(finishButton);
          expect(b.top, greaterThanOrEqualTo(view.top + kFinishEdge));
          expect(b.bottom, lessThanOrEqualTo(view.bottom - kFinishEdge));
          expect(b.bottom, lessThanOrEqualTo(size.height));
        }

        onScreen();
        finishes = 0;
        await t.tap(find.text('Finish workout'));
        await t.pump();
        expect(finishes, 1);

        // Scrolled to the end: the AI note shows, Finish is still on screen
        // (held at the top edge when the footer is taller than the view).
        await t.drag(find.byType(Scrollable), const Offset(0, -3000));
        await settle(t);
        onScreen();
        expect(t.getRect(find.text(kCoachMaxAiNote)).bottom,
            lessThanOrEqualTo(view.bottom));
        await t.tap(find.text('Finish workout'));
        await t.pump();
        expect(finishes, 2, reason: 'tappable at the end too, held or in place');

        // Cancel can be brought into view clear of Finish and tapped.
        await t.runAsync(() => Scrollable.ensureVisible(
              t.element(find.text('Cancel Workout')),
              alignment: 0.5,
            ));
        await settle(t);
        onScreen();
        final cancel = t.getRect(find.text('Cancel Workout'));
        expect(cancel.overlaps(t.getRect(finishButton).inflate(14)), isFalse);
        cancels = 0;
        await t.tap(find.text('Cancel Workout'));
        await t.pump();
        expect(cancels, 1);

        // And back to the top.
        await t.drag(find.byType(Scrollable), const Offset(0, 3000));
        await settle(t);
        onScreen();
        expect(t.takeException(), isNull);
      });
    }
  }

  testWidgets('held at the top edge over its footer: on top and tappable',
      (t) async {
    await pumpSheet(t, size: const Size(320, 568), text: 3);
    await t.drag(find.byType(Scrollable), const Offset(0, -3000));
    await settle(t);
    final b = t.getRect(finishButton);
    final v = t.getRect(find.byType(Scrollable));
    expect(b.top - v.top, closeTo(kFinishEdge, 0.5), reason: 'held at the top');
    expect(band, findsOneWidget);
    // The hit lands on Finish, not on the footer text scrolled under it.
    finishes = 0;
    cancels = 0;
    await t.tapAt(b.center);
    await t.pump();
    expect(finishes, 1);
    expect(cancels, 0);
  });

  testWidgets('held at the bottom edge: a band behind it, and taps still land',
      (t) async {
    await pumpSheet(t, size: const Size(320, 568), text: 3);
    expect(band, findsOneWidget);
    // The band paints under Finish and takes no taps.
    expect(
      find.ancestor(of: band, matching: find.byType(IgnorePointer)),
      findsWidgets,
    );
    final b = t.getRect(finishButton);
    final v = t.getRect(find.byType(Scrollable));
    expect(v.bottom - b.bottom, closeTo(kFinishEdge, 0.5));
  });

  for (final size in [const Size(320, 568), normal]) {
    testWidgets('the glow is not clipped at 3x on ${size.width.toInt()} wide, '
        'held or scrolled', (t) async {
      await pumpSheet(t, size: size, text: 3);
      final view = t.getRect(find.byType(Scrollable));
      final sheet = t.getRect(find.byType(CheckInSheetView));
      void inside() {
        final reach = t
            .getRect(finishButton)
            .inflate(kFinishGlowSpread + kFinishGlowBlur);
        for (final r in [view, sheet]) {
          expect(reach.left, greaterThanOrEqualTo(r.left));
          expect(reach.right, lessThanOrEqualTo(r.right));
          expect(reach.top, greaterThanOrEqualTo(r.top));
          expect(reach.bottom, lessThanOrEqualTo(r.bottom));
        }
      }

      expect(find.byKey(const ValueKey('checkin-glow')), findsOneWidget);
      inside();
      await t.drag(find.byType(Scrollable), const Offset(0, -150));
      await t.pump();
      inside();
      await t.drag(find.byType(Scrollable), const Offset(0, -3000));
      await settle(t);
      inside();
    });
  }
}
