import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/pair_ring.dart';
import 'package:gym_buddy_app/widgets/streak_badge.dart' show FlamePainter;

const _me = Color(0xFF112233);
const _buddy = Color(0xFF445566);
const _label = "Streak 14 days. You're in. danzabello hasn't checked in yet.";

// One instance: a new ThemeData per pump would animate on its own and hide
// whether the ring does.
final _theme = AppTheme.fromAccent(AccentPalette.emeraldInk);

Widget _host({
  bool meIn = false,
  bool buddyIn = false,
  bool ended = false,
  bool reduceMotion = false,
  double textScale = 1,
  double size = 60,
}) => MaterialApp(
  theme: _theme,
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        disableAnimations: reduceMotion,
        textScaler: TextScaler.linear(textScale),
      ),
      child: Center(
        child: PairRing(
          size: size,
          meColor: _me,
          buddyColor: _buddy,
          meIn: meIn,
          buddyIn: buddyIn,
          streak: 14,
          ended: ended,
          semanticLabel: _label,
        ),
      ),
    ),
  ),
);

final _flame = find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter is FlamePainter,
);

/// The ring's own arcs: left track, [left fill], right track, [right fill].
final _ring = find
    .descendant(of: find.byType(PairRing), matching: find.byType(CustomPaint))
    .first;

void main() {
  testWidgets('reads as one node with the caller\'s label', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_host(meIn: true));

    // Exact match: the number inside must not leak into the label.
    expect(tester.getSemantics(find.byType(PairRing)).label, _label);
    handle.dispose();
  });

  testWidgets('flame only when both are in, the number otherwise', (
    tester,
  ) async {
    for (final (meIn, buddyIn) in [
      (false, false),
      (true, false),
      (false, true),
    ]) {
      await tester.pumpWidget(_host(meIn: meIn, buddyIn: buddyIn));
      expect(_flame, findsNothing, reason: 'me $meIn, buddy $buddyIn');
      expect(find.text('14'), findsOneWidget);
    }

    await tester.pumpWidget(_host(meIn: true, buddyIn: true));
    expect(_flame, findsOneWidget);
  });

  testWidgets('both in below 48 px shows the number only', (tester) async {
    await tester.pumpWidget(_host(meIn: true, buddyIn: true, size: 47));

    expect(_flame, findsNothing);
    expect(find.text('14'), findsOneWidget);
  });

  testWidgets('both in at 48 px shows the flame and the number', (
    tester,
  ) async {
    await tester.pumpWidget(_host(meIn: true, buddyIn: true, size: 48));

    expect(_flame, findsOneWidget);
    expect(find.text('14'), findsOneWidget);
  });

  testWidgets('ended shows 0 and no flame', (tester) async {
    await tester.pumpWidget(_host(meIn: true, buddyIn: true, ended: true));

    expect(find.text('0'), findsOneWidget);
    expect(find.text('14'), findsNothing);
    expect(_flame, findsNothing);
  });

  testWidgets('a half going in fills over time', (tester) async {
    await tester.pumpWidget(_host());
    await tester.pumpWidget(_host(meIn: true));

    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpAndSettle();
    expect(
      _ring,
      paints
        ..arc(color: _me.withValues(alpha: 0.22))
        ..arc(color: _me)
        ..arc(color: _buddy.withValues(alpha: 0.22)),
    );
  });

  testWidgets('reduced motion shows the filled half at once', (tester) async {
    await tester.pumpWidget(_host(reduceMotion: true));
    await tester.pumpWidget(_host(meIn: true, reduceMotion: true));

    expect(tester.hasRunningAnimations, isFalse);
    expect(
      _ring,
      paints
        ..arc(color: _me.withValues(alpha: 0.22))
        ..arc(color: _me),
    );
  });

  testWidgets('largest text leaves the ring and its number the same size', (
    tester,
  ) async {
    await tester.pumpWidget(_host());
    final ring = tester.getSize(find.byType(PairRing));
    final number = tester.getSize(find.text('14'));

    await tester.pumpWidget(_host(textScale: 2));
    expect(tester.getSize(find.byType(PairRing)), ring);
    expect(tester.getSize(find.text('14')).height, number.height);
    expect(
      tester.widget<Text>(find.text('14')).style!.fontWeight,
      FontWeight.w900,
    );
  });
}
