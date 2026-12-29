import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/data/avatar_catalog.dart';
import 'package:gym_buddy_app/home_screen.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/user_avatar.dart';

// Pins the pure profile helpers and the avatar emoji data as they stood at the
// start of the client refactor (refactor/client-2026-11), so a move cannot
// change them.
void main() {
  group('formatYear', () {
    test('year of an ISO timestamp', () {
      expect(formatYear('2024-03-09T10:11:12.000Z'), '2024');
      expect(formatYear('2026-11-14'), '2026');
    });
    test('null and unparsable fall back to 2025', () {
      expect(formatYear(null), '2025');
      expect(formatYear(''), '2025');
      expect(formatYear('not a date'), '2025');
    });
  });

  group('avatar emoji data', () {
    const expected = {
      'lion': '🦁',
      'bear': '🐻',
      'eagle': '🦅',
      'shark': '🦈',
      'wolf': '🐺',
      'gorilla': '🦍',
      'tiger': '🐯',
      'buffalo': '🦬',
      'robot': '🤖',
      'flexed': '💪',
      'weightlifter': '🏋️',
      'runner': '🏃',
      'alien': '👽',
      'ninja': '🥷',
      'phoenix': '🦅',
      'unicorn': '🦄',
      'dragon': '🐉',
    };

    test('avatarEmoji gives each of the seventeen ids its emoji', () {
      expected.forEach((id, emoji) => expect(avatarEmoji(id), emoji, reason: id));
    });

    test('avatarEmoji gives an unknown or missing id the lion', () {
      expect(avatarEmoji(null), '🦁');
      expect(avatarEmoji(''), '🦁');
      expect(avatarEmoji('zebra'), '🦁');
      expect(avatarEmoji('Lion'), '🦁');
    });

    test('the catalogue lists the same ids with the same emoji', () {
      expect({for (final e in avatarCatalog) e.id: e.emoji}, expected);
    });

    testWidgets('an unknown or missing id shows the lion', (tester) async {
      // 'zebra' has no illustration, so the emoji fallback is what renders.
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
        home: const UserAvatar(avatarId: 'zebra'),
      ));
      expect(find.text('🦁'), findsOneWidget);
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
        home: const UserAvatar(),
      ));
      expect(find.text('🦁'), findsOneWidget);
    });
  });
}
