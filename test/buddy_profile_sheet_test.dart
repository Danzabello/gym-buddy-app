import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/buddy_profile_sheet.dart';

Widget _sheet({required int streak, DateTime? since}) => MaterialApp(
      theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
      home: Scaffold(
        body: SingleChildScrollView(
          child: BuddyProfileSheet(
            buddyDisplayName: 'Jordan',
            buddyUsername: 'jordanlifts',
            buddyAvatarId: 'no_such_avatar',
            buddyUserId: 'u1',
            currentStreak: streak,
            bestStreak: 31,
            totalWorkouts: 87,
            memberSince: since,
            buddyRingColor: const Color(0xFFA78BFA),
          ),
        ),
      ),
    );

void main() {
  testWidgets('streak 0: no flame badge, two stat tiles', (t) async {
    await t.pumpWidget(_sheet(streak: 0, since: DateTime(2026, 10, 3)));
    expect(find.byKey(const ValueKey('buddyFlame')), findsNothing);
    expect(find.text('Best streak'), findsOneWidget);
    expect(find.text('Workouts'), findsOneWidget);
    expect(find.text('Buddy since Oct 2026'), findsOneWidget);
    expect(find.text('J'), findsOneWidget); // initial, not the lion
  });

  testWidgets('streak > 0: flame badge carries the streak', (t) async {
    await t.pumpWidget(_sheet(streak: 14, since: DateTime(2026, 10, 3)));
    await t.pumpAndSettle();
    final flame = find.byKey(const ValueKey('buddyFlame'));
    expect(flame, findsOneWidget);
    expect(find.descendant(of: flame, matching: find.text('14')),
        findsOneWidget);
    final ring = t.widget<Container>(find.byKey(const ValueKey('buddyRing')));
    final border = (ring.decoration as BoxDecoration).border as Border;
    expect(border.top.color, const Color(0xFFA78BFA));
  });

  testWidgets('memberSince null: no Buddy since line', (t) async {
    await t.pumpWidget(_sheet(streak: 3));
    expect(find.byKey(const ValueKey('buddySince')), findsNothing);
    expect(find.textContaining('Buddy since'), findsNothing);
  });
}
