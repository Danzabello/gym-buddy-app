import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/profile_view_dialog.dart';

// The shared-streak row draws a flame icon in the warn circle, not the team emoji.
void main() {
  testWidgets('shows the flame icon and no emoji text', (t) async {
    final colors = AppColors.fromAccent(AccentPalette.emeraldInk);
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
      home: Scaffold(
        body: Builder(
          builder: (c) => profileStreakCard(
            {
              'team_name': 'Iron Pair',
              'team_emoji': '🏋️',
              'current_streak': 5,
              'longest_streak': 9,
            },
            colors,
            Theme.of(c).colorScheme,
          ),
        ),
      ),
    ));

    final icon = t.widget<Icon>(find.byIcon(Icons.local_fire_department_rounded));
    expect(icon.size, 18);
    expect(icon.color, colors.warn);
    expect(find.text('🏋️'), findsNothing);
    expect(find.text('Iron Pair'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
  });
}
