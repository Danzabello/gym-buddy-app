import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/widgets/midnight_background.dart';

/// The page that is shown lies on the night picture, and the keyboard neither
/// moves, squashes nor repaints it. On a screen of 376 x 835.
Future<void> expectNightBehind(WidgetTester t) async {
  final picture = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is MidnightPainter);
  // A new one comes with every repaint.
  Layer? painted() =>
      t.renderObject(find.ancestor(of: picture, matching: find.byType(RepaintBoundary)).first).debugLayer!.firstChild;
  final page = find.descendant(of: find.byType(MidnightBackground), matching: find.byType(Scaffold));
  double room() => t.state<ScaffoldState>(page).context.size!.height;

  expect(picture, findsOneWidget);
  expect(t.widget<Scaffold>(page).backgroundColor, Colors.transparent);
  expect(t.getRect(picture), const Rect.fromLTWH(0, 0, 376, 835));
  expect(room(), 835);
  // Light symbols on the dark sky.
  expect(SystemChrome.latestStyle?.statusBarIconBrightness, Brightness.light);

  final before = painted();
  expect(before, isNotNull);
  final field = find.byType(TextField);
  await t.tap(field);
  t.view.viewInsets = const FakeViewPadding(bottom: 280);
  await t.pumpAndSettle();
  expect(MediaQuery.viewInsetsOf(t.element(page)).bottom, 280, reason: 'the keyboard is open');
  expect(t.getRect(picture), const Rect.fromLTWH(0, 0, 376, 835));
  expect(painted(), same(before), reason: 'not repainted');

  t.view.physicalSize = const Size(400, 835);
  await t.pumpAndSettle();
  expect(painted(), isNot(same(before)), reason: 'a new size does repaint it');
}
