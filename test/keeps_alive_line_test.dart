import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/pages/schedule_deps.dart';

import 'support/fake_supabase_instance.dart';

const _me = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';

Map<String, dynamic> _team(String buddy, int streak, List<String> inToday) => {
      'team_id': 't$buddy',
      'streak_id': 's$buddy',
      'team_name': 'Team $buddy',
      'team_emoji': 'x',
      'current_streak': streak,
      'best_streak': streak,
      'is_coach_max_team': false,
      'members': [
        {'user_id': _me, 'display_name': 'Me'},
        {'user_id': buddy, 'display_name': buddy},
      ],
      'today_check_ins': [
        for (final id in inToday)
          {'user_id': id, 'checked_in_at': DateTime.now().toUtc().toIso8601String()},
      ],
    };

/// The streak on the workout card, "Day 3 streak: this workout keeps it alive". 0 hides the line.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => FakeSupabaseInstance.init(_me));

  Future<int> days(List<Map<String, dynamic>> teams) {
    FakeSupabaseInstance.reply = (req) =>
        req.url.pathSegments.last == 'get_user_streaks' ? teams : <Object>[];
    return ScheduleDeps.live().loadStreak();
  }

  test('nobody in, or only the buddy: my longest streak', () async {
    expect(await days([_team('sam', 3, []), _team('jo', 9, ['jo'])]), 9);
  });

  test('I am in today: no streak needs this workout', () async {
    expect(await days([_team('sam', 3, [_me]), _team('jo', 9, [_me, 'jo'])]), 0);
  });

  test('a streak my check-in did not count for still does', () async {
    expect(await days([_team('sam', 3, []), _team('jo', 9, [_me])]), 3);
  });
}
