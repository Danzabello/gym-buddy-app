import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/home_screen.dart';
import 'package:gym_buddy_app/widgets/avatars/animated_coach_max.dart';

void main() {
  Future<AnimatedCoachMax> face(WidgetTester t, double size, bool focused,
      {bool reduceMotion = false}) async {
    await t.pumpWidget(MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: Scaffold(body: coachMaxWheelFace(size, focused)),
      ),
    ));
    return t.widget<AnimatedCoachMax>(find.byType(AnimatedCoachMax));
  }

  testWidgets('focused slot animates, peeked slot stays still', (t) async {
    expect((await face(t, 108, true)).animate, isTrue);
    expect(t.binding.transientCallbackCount, greaterThan(0),
        reason: 'the focused slot runs a ticker');
    expect((await face(t, 76, false)).animate, isFalse);
  });

  testWidgets('focused slot draws no ticker with remove-animations on',
      (t) async {
    await face(t, 108, true, reduceMotion: true);
    expect(t.binding.transientCallbackCount, 0);
  });
}
