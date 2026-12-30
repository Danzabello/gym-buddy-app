import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/services/friend_service.dart';
import 'package:gym_buddy_app/services/tab_refresh.dart';

import 'support/fake_supabase_instance.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => FakeSupabaseInstance.init('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'));

  test('removing a buddy reloads every tab that showed them, their workouts too', () async {
    for (final t in tabRefresh.values) {
      t.stale = false;
    }
    FakeSupabaseInstance.reply = (_) => true;
    expect(await FriendService().removeFriend('sam'), isTrue);
    expect({for (final t in tabRefresh.entries) if (t.value.stale) t.key},
        {AppTab.schedule, AppTab.friends, AppTab.dashboard, AppTab.profile});
  });
}
