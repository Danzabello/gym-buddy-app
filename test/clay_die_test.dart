import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/widgets/clay_die.dart';

Widget _host(Widget child, {bool reduce = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduce),
        child: Scaffold(body: Center(child: child)),
      ),
    );

void main() {
  testWidgets('renders at 16, 20 and 40 px', (t) async {
    await t.pumpWidget(_host(const Row(mainAxisSize: MainAxisSize.min, children: [
      ClayDie(size: 16),
      ClayDie(size: 20, topPips: 1),
      ClayDie(size: 40, topPips: 6),
    ])));
    expect(t.takeException(), isNull);
    expect(t.getSize(find.byType(ClayDie).last), const Size(40, 40));
  });

  testWidgets('every pip count paints', (t) async {
    for (var n = 1; n <= 6; n++) {
      await t.pumpWidget(_host(ClayDie(size: 40, topPips: n)));
      expect(t.takeException(), isNull);
    }
  });

  testWidgets('a roll swaps the pips to a different count and settles', (t) async {
    Widget die(int trig) => _host(ClayDie(size: 40, topPips: 3, rollTrigger: trig));
    await t.pumpWidget(die(0));
    final state = t.state<ClayDieState>(find.byType(ClayDie));
    await t.pumpWidget(die(1));
    expect(state.rolling, isTrue);
    await t.pump(const Duration(milliseconds: 500));
    expect(state.shownPips, isNot(3));
    final after = state.shownPips;
    await t.pump(const Duration(milliseconds: 500));
    expect(state.rolling, isFalse);
    expect(state.shownPips, after);
  });

  testWidgets('disableAnimations: pips swap at once and nothing moves', (t) async {
    Widget die(int trig) =>
        _host(ClayDie(size: 40, topPips: 3, rollTrigger: trig), reduce: true);
    await t.pumpWidget(die(0));
    final state = t.state<ClayDieState>(find.byType(ClayDie));
    await t.pumpWidget(die(1));
    expect(state.shownPips, isNot(3));
    expect(state.rolling, isFalse);
    final tr = t.widget<Transform>(find.descendant(
        of: find.byType(ClayDie), matching: find.byType(Transform)).first);
    expect(tr.transform.isIdentity(), isTrue);
  });
}
