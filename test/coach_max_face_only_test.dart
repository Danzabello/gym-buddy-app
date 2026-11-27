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
}
