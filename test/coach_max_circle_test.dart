import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/avatars/coach_max_circle.dart';

void main() {
  for (final accent in AccentTheme.values) {
    testWidgets('circle and ring build at every size on ${accent.name}', (t) async {
      final p = AccentPalette.forTheme(accent);
      final colors = AppColors.fromAccent(p);
      await t.pumpWidget(MaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: p.avatarRing)
              .copyWith(primary: p.avatarRing),
          extensions: [colors],
        ),
        home: Scaffold(
          body: Builder(builder: (context) {
            return Wrap(children: [
              for (final s in [16.0, 26.0, 36.0, 40.0, 46.0, 84.0])
                Container(
                  width: s,
                  height: s,
                  decoration: coachMaxCircleDecoration(context),
                  foregroundDecoration: coachMaxRingDecoration(context, s),
                ),
            ]);
          }),
        ),
      ));
      expect(t.takeException(), isNull);

      final ctx = t.element(find.byType(Scaffold));
      final fill = coachMaxCircleDecoration(ctx);
      expect(fill.color, colors.claySurface); // opaque base under the glow
      final g = fill.gradient! as RadialGradient;
      expect(g.colors.first, colors.info.withValues(alpha: 0.75));
      expect(g.colors.last, colors.claySurface);
      final ring = coachMaxRingDecoration(ctx, 36);
      expect((ring.border! as Border).top.color,
          Theme.of(ctx).colorScheme.primary.withValues(alpha: 0.6));
    });
  }

  test('ring width follows the size rule', () {
    expect(coachMaxRingWidth(16), 1);
    expect(coachMaxRingWidth(23.9), 1);
    expect(coachMaxRingWidth(24), 1.5);
    expect(coachMaxRingWidth(26), 1.5);
    expect(coachMaxRingWidth(35.9), 1.5);
    expect(coachMaxRingWidth(36), 2);
    expect(coachMaxRingWidth(84), 2);
  });
}
