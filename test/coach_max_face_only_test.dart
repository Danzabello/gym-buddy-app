import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/widgets/avatars/animated_coach_max.dart';

void main() {
  testWidgets('faceOnly Coach Max builds at 16 and 40 px', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: Row(children: [
        AnimatedCoachMax(size: 16, faceOnly: true, animate: false),
        AnimatedCoachMax(size: 40, faceOnly: true, animate: false),
      ]),
    ));
    expect(t.takeException(), isNull);
    expect(find.byType(AnimatedCoachMax), findsNWidgets(2));
    expect(t.getSize(find.byType(AnimatedCoachMax).first), const Size(16, 16));
    expect(t.getSize(find.byType(AnimatedCoachMax).last), const Size(40, 40));
  });

  // The dashboard header uses the widget's defaults (animate, idle) in a 36 px
  // ClipOval; the widget itself honours reduced motion and owns its ticker.
  Widget header({required bool reduce}) => MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduce),
          child: const Scaffold(
            body: Center(child: ClipOval(child: AnimatedCoachMax(size: 36))),
          ),
        ),
      );

  testWidgets('header Coach Max animates by default and disposes cleanly', (t) async {
    await t.pumpWidget(header(reduce: false));
    await t.pump(const Duration(seconds: 1));
    expect(t.takeException(), isNull);
    expect(t.binding.hasScheduledFrame, isTrue); // the ticker is running
    await t.pumpWidget(const SizedBox()); // disposed with the ticker live
    expect(t.takeException(), isNull);
  });

  testWidgets('header Coach Max stands still with disableAnimations', (t) async {
    await t.pumpWidget(header(reduce: true));
    await t.pumpAndSettle(); // would time out if a ticker were running
    expect(t.takeException(), isNull);
    expect(find.byType(AnimatedCoachMax), findsOneWidget);
  });
}
