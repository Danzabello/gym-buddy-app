import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/quiet_close_button.dart';

void main() {
  testWidgets('QuietCloseButton builds and a tap pops the route', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: ThemeData(extensions: [AppColors.fromAccent(AccentPalette.emeraldInk)]),
      home: Builder(
        builder: (context) => Scaffold(
          body: ElevatedButton(
            onPressed: () => showDialog(
                context: context,
                builder: (_) => const Dialog(child: QuietCloseButton())),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.text('Close'), findsOneWidget);
    await t.tap(find.text('Close'));
    await t.pumpAndSettle();
    expect(find.text('Close'), findsNothing);
  });

  testWidgets('a custom onTap replaces the pop', (t) async {
    var taps = 0;
    await t.pumpWidget(MaterialApp(
      theme: ThemeData(extensions: [AppColors.fromAccent(AccentPalette.emeraldInk)]),
      home: Scaffold(body: QuietCloseButton(onTap: () => taps++, verticalPadding: 14)),
    ));
    await t.tap(find.text('Close'));
    expect(taps, 1);
  });
}
