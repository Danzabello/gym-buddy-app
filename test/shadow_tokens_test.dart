import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';

// The soft shadows and the scrim must be the same pixels on every skin.
void main() {
  final skins = <String, AppColors>{
    for (final t in AccentTheme.values)
      t.name: AppColors.fromAccent(AccentPalette.forTheme(t)),
    'light': AppColors.light,
    'dark': AppColors.dark,
  };

  // Alphas the call sites used before the tokens existed.
  Color black(double a) => Colors.black.withValues(alpha: a);

  for (final e in skins.entries) {
    test('shadowSoft tokens are black at the old alphas on ${e.key}', () {
      final c = e.value;
      expect(c.shadowSoft03.toARGB32(), black(0.03).toARGB32());
      expect(c.shadowSoft04.toARGB32(), black(0.04).toARGB32());
      expect(c.shadowSoft05.toARGB32(), black(0.05).toARGB32());
      expect(c.shadowSoft12.toARGB32(), black(0.12).toARGB32());
      expect(c.shadowSoft24.toARGB32(), black(0.24).toARGB32());
      expect(c.shadowSoft30.toARGB32(), black(0.3).toARGB32());
    });
  }

  test('copyWith and lerp keep the shadow tokens', () {
    final a = skins['emeraldInk']!, b = skins['signalBlue']!;
    expect(a.copyWith().shadowSoft12, a.shadowSoft12);
    expect(a.copyWith().shadowSoft24, a.shadowSoft24);
    expect(a.lerp(b, 0.5).shadowSoft30, a.shadowSoft30);
  });

  for (final t in AccentTheme.values) {
    test('scrim is black on ${t.name}', () {
      final scrim = AppTheme.fromAccent(AccentPalette.forTheme(t))
          .colorScheme
          .scrim;
      // black54 as it was written: 0x8A alpha over black.
      expect(scrim.withAlpha(0x8A).toARGB32(), Colors.black54.toARGB32());
    });
  }
}
