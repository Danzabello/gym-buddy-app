import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';

// actionDeep and toastInfo are the same on every skin and survive copyWith and
// lerp. The contrast guard is the default skin, Emerald Ink.
void main() {
  final skins = <String, AppColors>{
    for (final t in AccentTheme.values)
      t.name: AppColors.fromAccent(AccentPalette.forTheme(t)),
    'light': AppColors.light,
    'dark': AppColors.dark,
  };

  for (final e in skins.entries) {
    test('actionDeep and toastInfo on ${e.key}', () {
      expect(e.value.actionDeep.toARGB32(), 0xFFC2410C);
      expect(e.value.toastInfo.toARGB32(), 0xFF2196F3);
    });
  }

  test('actionDeep and toastInfo survive copyWith and lerp', () {
    final a = skins['emeraldInk']!, b = skins['signalBlue']!;
    expect(a.copyWith().actionDeep, a.actionDeep);
    expect(a.copyWith().toastInfo, a.toastInfo);
    expect(a.copyWith(toastInfo: Colors.red).toastInfo, Colors.red);
    expect(a.lerp(b, 0.5).actionDeep, a.actionDeep);
    expect(a.lerp(b, 0.5).toastInfo, a.toastInfo);
  });

  group('Emerald Ink contrast, 4.5:1 floor', () {
    final c = skins['emeraldInk']!;
    double of(Color fg, Color bg) => AppColors.contrastRatio(fg, bg);

    test('white on actionDeep (5.18)', () {
      expect(of(Colors.white, c.actionDeep), greaterThanOrEqualTo(4.5));
    });

    // Ratios of the text readableForeground picks, with Emerald Ink's fills.
    final fills = <String, Color>{
      'action (4.98)': c.streakOrange,
      'success (6.99)': c.success,
      'danger (6.41)': c.danger,
      'info (6.05)': c.info,
      'warn (10.63)': c.warn,
      'toastInfo (5.68)': c.toastInfo,
      'neutral toast, inkMuted (10.79)': c.inkMuted,
    };
    for (final f in fills.entries) {
      test('readableForeground on ${f.key}', () {
        final fg = c.readableForeground(f.value);
        expect(of(fg, f.value), greaterThanOrEqualTo(4.5));
      });
    }
  });
}
