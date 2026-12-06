import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/services/achievement_service.dart';

void main() {
  test('the app no longer asks the server for personal_best', () {
    expect(kStreakAchievementIds, isNot(contains('personal_best')));
    expect(kStreakAchievementIds, hasLength(9));
  });

  test('the removal migration deletes user rows first and never touches the ledgers', () {
    final sql = File('supabase/migrations/20261204120000_remove_personal_best.sql')
        .readAsLinesSync()
        .where((l) => !l.trimLeft().startsWith('--'))
        .join('\n');
    final users = sql.indexOf(
        "DELETE FROM public.user_achievements WHERE achievement_id = 'personal_best';");
    final row = sql.indexOf("DELETE FROM public.achievements WHERE id = 'personal_best';");
    expect(users, isNonNegative);
    expect(row, greaterThan(users), reason: 'user rows reference the achievement row');
    // The verifier reads both ledgers; nothing here writes to them.
    final ledgerWrite = RegExp(r'(INSERT INTO|UPDATE|DELETE FROM)\s+(public\.)?(coin|xp)_transactions',
        caseSensitive: false);
    expect(ledgerWrite.hasMatch(sql), isFalse, reason: 'coins and xp already paid stay');
    expect(sql, isNot(contains("p_achievement_id = 'personal_best'")),
        reason: 'the verifier branch is gone');
    expect(RegExp(r'REVOKE EXECUTE ON FUNCTION public\.verify_achievement_progress\(text\) FROM PUBLIC, anon;')
        .hasMatch(sql), isTrue);
    expect(sql, contains("SET search_path TO 'public'"));
  });
}
