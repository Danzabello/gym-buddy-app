import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/status_toast.dart';

// Each kind paints its token as the fill and the readable ink as the text.
void main() {
  final skin = AppTheme.fromAccent(AccentPalette.emeraldInk);
  final c = AppColors.fromAccent(AccentPalette.emeraldInk);

  final expected = <StatusKind, Color>{
    StatusKind.warn: c.warn,
    StatusKind.info: c.toastInfo,
    StatusKind.success: c.success,
    StatusKind.danger: c.danger,
    StatusKind.neutral: c.inkMuted,
  };

  for (final e in expected.entries) {
    testWidgets('${e.key.name} toast fill and text', (tester) async {
      late BuildContext ctx;
      await tester.pumpWidget(MaterialApp(
        theme: skin,
        home: Scaffold(body: Builder(builder: (b) {
          ctx = b;
          return const SizedBox();
        })),
      ));
      showStatusToast(ctx, e.key, 'Hello', icon: Icons.check_circle);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final bar = tester.widget<SnackBar>(find.byType(SnackBar));
      expect(bar.backgroundColor, e.value);
      final ink = c.readableForeground(e.value);
      expect(tester.widget<Text>(find.text('Hello')).style!.color, ink);
      expect(tester.widget<Icon>(find.byIcon(Icons.check_circle)).color, ink);
    });
  }

  testWidgets('busy shows a spinner in the text colour and no icon',
      (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      theme: skin,
      home: Scaffold(body: Builder(builder: (b) {
        ctx = b;
        return const SizedBox();
      })),
    ));
    showStatusToast(ctx, StatusKind.neutral, 'Working', busy: true);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    final spinner = tester
        .widget<CircularProgressIndicator>(find.byType(CircularProgressIndicator));
    expect(spinner.color, c.readableForeground(c.inkMuted));
    expect(find.byType(Icon), findsNothing);
  });
}
