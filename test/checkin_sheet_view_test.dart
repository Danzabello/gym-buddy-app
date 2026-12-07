import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/services/coin_service.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/coin_glyph.dart';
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
    Future<CoinPreview?> Function()? loadCoins,
    bool coinsReady = true,
    DateTime Function()? now,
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
                  loadCoins: loadCoins,
                  coinsReady: coinsReady,
                  now: now ?? DateTime.now,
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
    // Last in screen-reader order (Finish paints over its footer, so it is
    // later in the tree, but it reads in place, above the note).
    final labels = <String>[];
    void walk(SemanticsNode n) {
      if (n.label.isNotEmpty) labels.add(n.label);
      n
          .debugListChildrenInOrder(DebugSemanticsDumpOrder.traversalOrder)
          .forEach(walk);
    }

    walk(
      RendererBinding.instance.renderViews.first.owner!.semanticsOwner!
          .rootSemanticsNode!,
    );
    expect(labels.last, kCoachMaxAiNote);
    expect(
      labels.indexWhere((l) => l.contains('Finish workout')),
      lessThan(labels.indexWhere((l) => l.contains('Cancel Workout'))),
    );
    final style = t.widget<Text>(note).style!;
    expect(style.color, c.subtleText);
    expect(style.fontSize, 10.5);
    expect(style.fontWeight, FontWeight.w700);
    // Nothing between the note and the sheet fades it. (The scroll view's
    // overscroll stretch is a transform, not a fade, so it does not count.)
    final sheet = t.renderObject(find.byType(CheckInSheetView));
    for (RenderObject? r = t.renderObject(note); r != sheet; r = r!.parent) {
      if (r is RenderOpacity) expect(r.opacity, 1, reason: 'Opacity above the note');
      if (r is RenderAnimatedOpacity) {
        expect(r.opacity.value, 1, reason: 'a fade above the note');
      }
    }
    expect(t.getSemantics(note).label, kCoachMaxAiNote);
    semantics.dispose();
  });

  group('coin preview', () {
    Future<void> pumpTile(WidgetTester t, CoinPreview? p,
        {double scale = 1, bool reduce = false, bool settle = true}) async {
      await t.pumpWidget(MaterialApp(
        theme: skin,
        home: Material(
          child: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Center(
              child: SizedBox(
                width: 148,
                child: CheckInCoinTile(preview: p, reduceMotion: reduce),
              ),
            ),
          ),
        ),
      ));
      if (settle) {
        await t.pump(const Duration(milliseconds: 300));
        await t.pump();
      }
    }

    Color? colorOf(WidgetTester t, String text) =>
        t.widget<Text>(find.text(text)).style!.color;

    const counted =
        CoinPreview(total: 0, reason: CoinPreviewReason.alreadyCheckedIn);
    const limit = CoinPreview(
        total: 0, reason: CoinPreviewReason.dailyLimit, capped: true);
    const waiting =
        CoinPreview(total: 0, reason: CoinPreviewReason.dayNotClosed);
    const fifteen =
        CoinPreview(total: 15, reason: CoinPreviewReason.ok, base: 10, coop: 5);

    testWidgets('unknown, no session and no teams show today\'s tile',
        (t) async {
      for (final p in <CoinPreview?>[
        null,
        const CoinPreview(total: 0, reason: CoinPreviewReason.notEligible),
        const CoinPreview(total: 0, reason: CoinPreviewReason.noTeams),
      ]) {
        await pumpTile(t, p);
        expect(t.widget<CoinGlyph>(find.byType(CoinGlyph)).size, 22);
        expect(find.text('Coins'), findsOneWidget);
        expect(find.text('on finish'), findsOneWidget);
        expect(find.textContaining('+'), findsNothing);
      }
    });

    testWidgets('a known number: "+N" over "on finish" in the streak style',
        (t) async {
      await pumpTile(t, fifteen);
      expect(find.text('+15'), findsOneWidget);
      expect(find.text('on finish'), findsOneWidget);
      final style = t.widget<Text>(find.text('+15')).style!;
      expect(style.fontSize, 15);
      expect(style.fontWeight, FontWeight.w900);
      expect(style.color, skin.colorScheme.onSurface);
      expect(t.widget<CoinGlyph>(find.byType(CoinGlyph)).size, 22);
    });

    testWidgets('limit and already counted are dimmed and never "+0"',
        (t) async {
      await pumpTile(t, limit);
      expect(find.text('Limit reached'), findsOneWidget);
      expect(find.text('today'), findsOneWidget);
      expect(colorOf(t, 'Limit reached'), c.subtleText);
      expect(t.widget<CoinGlyph>(find.byType(CoinGlyph)).size, 22);
      expect(find.text('+0'), findsNothing);

      await pumpTile(t, counted);
      expect(find.text('Already counted'), findsOneWidget);
      expect(find.text('today'), findsOneWidget);
      expect(colorOf(t, 'Already counted'), c.subtleText);
      expect(find.text('+0'), findsNothing);
    });

    testWidgets('screen readers hear one phrase that says coins', (t) async {
      final semantics = t.ensureSemantics();
      for (final (p, spoken) in <(CoinPreview?, String)>[
        (null, 'Coins on finish'),
        (fifteen, '15 coins on finish'),
        (limit, 'Coin limit reached today'),
        (counted, 'Coins already counted today'),
        (waiting, 'Coins when buddy is in'),
      ]) {
        await pumpTile(t, p);
        expect(find.bySemanticsLabel(spoken), findsOneWidget, reason: spoken);
      }
      semantics.dispose();
    });

    testWidgets('a day only the buddy can close says when the coins come',
        (t) async {
      await pumpTile(t, waiting);
      expect(find.text('Coins'), findsOneWidget);
      expect(find.text('when buddy is in'), findsOneWidget);
    });

    testWidgets('the number cross-fades in over about 200 ms', (t) async {
      await pumpTile(t, null);
      await pumpTile(t, fifteen, settle: false);
      await t.pump(const Duration(milliseconds: 100));
      expect(find.text('Coins'), findsOneWidget); // fading out
      expect(find.text('+15'), findsOneWidget); // fading in
      await t.pump(const Duration(milliseconds: 150));
      await t.pump();
      expect(find.text('Coins'), findsNothing);
      expect(find.text('+15'), findsOneWidget);
    });

    testWidgets('reduced motion swaps at once', (t) async {
      await pumpTile(t, null, reduce: true);
      await pumpTile(t, fifteen, reduce: true, settle: false);
      await t.pump();
      expect(find.text('+15'), findsOneWidget);
      expect(find.text('Coins'), findsNothing);
    });

    testWidgets(
        'every line stays on one line at 1.0x, 1.3x and 2.0x in a 148 px tile',
        (t) async {
      for (final p in [
        counted,
        limit,
        waiting,
        const CoinPreview(total: 325, reason: CoinPreviewReason.ok),
      ]) {
        for (final scale in [1.0, 1.3, 2.0]) {
          await pumpTile(t, p, scale: scale);
          expect(t.takeException(), isNull);
          for (final para in t.renderObjectList<RenderParagraph>(
              find.descendant(
                  of: find.byType(CheckInCoinTile),
                  matching: find.byType(RichText)))) {
            expect(para.didExceedMaxLines, isFalse,
                reason: '${para.text.toPlainText()} at $scale');
          }
          for (final box in t.renderObjectList<RenderBox>(find.descendant(
              of: find.byType(CheckInCoinTile),
              matching: find.byType(FittedBox)))) {
            expect(box.size.width, lessThanOrEqualTo(148 - 24 - 22 - 10 + 0.01));
          }
        }
      }
    });

    testWidgets('opening the sheet does not wait for the preview', (t) async {
      var calls = 0;
      final never = Completer<CoinPreview?>();
      await pumpSheet(t,
          elapsed: const Duration(minutes: 5),
          loadCoins: () {
            calls++;
            return never.future;
          });
      expect(find.text('Finish workout'), findsOneWidget);
      expect(find.text('of 30 min goal'), findsOneWidget);
      expect(find.text('Coins'), findsOneWidget);
      expect(find.text('on finish'), findsOneWidget);
      expect(calls, 1);
    });

    testWidgets('nothing is asked before the session row exists', (t) async {
      var calls = 0;
      await pumpSheet(t,
          elapsed: const Duration(minutes: 5),
          coinsReady: false,
          loadCoins: () async {
            calls++;
            return fifteen;
          });
      expect(calls, 0);
      expect(find.text('Coins'), findsOneWidget);
    });

    testWidgets(
        'the answer shows; the goal refreshes once; ticks never; 20 s apart at most',
        (t) async {
      var calls = 0;
      var clock = DateTime(2026, 12, 1, 12);
      var answer = const CoinPreview(total: 10, reason: CoinPreviewReason.ok);
      final e = await pumpSheet(t,
          elapsed: const Duration(minutes: 29),
          now: () => clock,
          loadCoins: () async {
            calls++;
            return answer;
          });
      await t.pump(const Duration(milliseconds: 300));
      expect(calls, 1);
      expect(find.text('+10'), findsOneWidget);

      // Timer ticks do not ask.
      for (var i = 1; i <= 30; i++) {
        e.value = Duration(minutes: 29, seconds: i);
        clock = clock.add(const Duration(seconds: 1));
        await t.pump();
      }
      expect(calls, 1);

      // The goal asks once (30 s after the last ask); a buddy checked in: +15.
      answer = fifteen;
      e.value = const Duration(minutes: 30);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.pump();
      expect(calls, 2);
      expect(find.text('+15'), findsOneWidget);
      for (var i = 1; i <= 30; i++) {
        e.value = Duration(minutes: 30, seconds: i);
        clock = clock.add(const Duration(seconds: 1));
        await t.pump();
      }
      expect(calls, 2);

      // Back from the background: once, and not again within 20 s.
      void bounce() {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      }

      bounce();
      expect(calls, 3);
      clock = clock.add(const Duration(seconds: 19));
      bounce();
      expect(calls, 3);
      clock = clock.add(const Duration(seconds: 2));
      bounce();
      expect(calls, 4);
      await t.pump(const Duration(milliseconds: 300));
    });

    testWidgets('a goal within 20 s of the last ask does not ask again',
        (t) async {
      var calls = 0;
      var clock = DateTime(2026, 12, 1, 12);
      final e = await pumpSheet(t,
          elapsed: const Duration(minutes: 29, seconds: 50),
          now: () => clock,
          loadCoins: () async {
            calls++;
            return fifteen;
          });
      clock = clock.add(const Duration(seconds: 10));
      e.value = const Duration(minutes: 30);
      await t.pump();
      expect(calls, 1);
      await t.pump(const Duration(milliseconds: 300));
    });

    testWidgets('a failed refresh falls back to unknown, never 0', (t) async {
      var clock = DateTime(2026, 12, 1, 12);
      CoinPreview? answer = fifteen;
      final e = await pumpSheet(t,
          elapsed: const Duration(minutes: 29),
          now: () => clock,
          loadCoins: () async => answer);
      await t.pump(const Duration(milliseconds: 300));
      expect(find.text('+15'), findsOneWidget);
      answer = null;
      clock = clock.add(const Duration(minutes: 1));
      e.value = const Duration(minutes: 30);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.pump();
      expect(find.text('+15'), findsNothing);
      expect(find.text('Coins'), findsOneWidget);
      expect(find.text('on finish'), findsOneWidget);
    });
  });
}
