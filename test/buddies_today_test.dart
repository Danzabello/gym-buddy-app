import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/home/buddies_layout.dart';
import 'package:gym_buddy_app/home/buddy_scene.dart';
import 'package:gym_buddy_app/pages/chat_thread_page.dart';
import 'package:gym_buddy_app/services/chat_service.dart' show ChatService;
import 'package:gym_buddy_app/services/tab_refresh.dart';
import 'package:gym_buddy_app/theme/accent_theme_provider.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/buddy_chat_row.dart';
import 'package:gym_buddy_app/widgets/friends_page_modern.dart';
import 'package:gym_buddy_app/widgets/pair_ring.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_supabase_instance.dart';
import 'support/roboto.dart';

const _me = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const _sam = 'bbbbbbbb-0001-4aaa-8aaa-aaaaaaaaaaaa';
const _alex = 'bbbbbbbb-0002-4aaa-8aaa-aaaaaaaaaaaa';
const _kim = 'bbbbbbbb-0003-4aaa-8aaa-aaaaaaaaaaaa';
const _coach = '00000000-0000-0000-0000-000000000001';

/// Who is in today on the Buddies tab: known, not known, and changing while the
/// tab is open.
void main() {
  setUpAll(() async {
    await FakeSupabaseInstance.init(_me);
    await loadRoboto();
  });

  late DateTime now;
  late Set<String> down; // reads that fail; '*': all
  late Set<String> inToday;
  late Map<String, String> buddies; // id to name
  late int requests;
  Completer<void>? gate; // holds the buddies back
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    ChatService.session = null;
    now = DateTime(2026, 12, 30, 12);
    down = {};
    inToday = {_sam};
    buddies = {_sam: 'Sam', _alex: 'Alex'};
    requests = 0;
    gate = null;
    FakeSupabaseInstance.calls.clear();
    Map<String, dynamic> team(String id, String name, int streak) => {
          'team_id': 't$id',
          'streak_id': 's$id',
          'team_name': name,
          'team_emoji': 'x',
          'current_streak': streak,
          'best_streak': streak,
          'is_coach_max_team': id == _coach,
          'members': [
            {'user_id': _me, 'display_name': 'Me'},
            {'user_id': id, 'display_name': name},
          ],
          'today_check_ins': [
            for (final u in inToday)
              if (u == id || u == _me) {'user_id': u, 'checked_in_at': '2026-12-30T09:00:00Z'},
          ],
        };
    FakeSupabaseInstance.reply = (req) {
      var what = req.url.pathSegments.last;
      if (req.url.queryParameters['status'] == 'eq.pending') what = 'requests';
      if (down.contains('*') || down.contains(what)) {
        return http.Response('{"code":"500","message":"no"}', 500,
            headers: {'content-type': 'application/json; charset=utf-8'}, request: req);
      }
      return switch (what) {
        'friendships' when req.url.queryParameters['status'] == 'eq.accepted' =>
          (gate?.future ?? Future<void>.value()).then((_) => [
                for (final id in buddies.keys)
                  {'id': 'f$id', 'user_id': _me, 'friend_id': id, 'status': 'accepted'},
              ]),
        'requests' => [
            for (var i = 0; i < requests; i++) {'id': 'p$i'},
          ],
        'user_profiles' => [
            for (final e in buddies.entries) {'id': e.key, 'display_name': e.value},
          ],
        'get_user_streaks' => [team(_coach, 'Coach Max', 9), team(_sam, 'Sam', 14), team(_alex, 'Alex', 3)],
        'daily_team_checkins' => [
            for (final u in inToday)
              if (u != _me) {'user_id': u},
          ],
        'user_inventory' => [
            {'user_id': _sam, 'shop_items': {'color_hex': '#3366FF'}},
          ],
        _ => <Object>[],
      };
    };
  });
  tearDown(() => shownTab.value = null);

  Future<void> pump(WidgetTester t, {Key? key}) async {
    t.view.physicalSize = const Size(376, 835);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ChangeNotifierProvider(
      create: (_) => AccentThemeProvider(),
      child: MaterialApp(
        theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
        home: FriendsPageModern(key: key, now: () => now),
      ),
    ));
    await t.pumpAndSettle();
  }

  /// The tab as after a start of the app.
  Future<void> restart(WidgetTester t) => pump(t, key: UniqueKey());

  /// Name to "is the tent lit"; empty without tents.
  Map<String, bool> tents(WidgetTester t) =>
      {for (final b in t.widget<BuddyScene>(find.byType(BuddyScene)).buddies) b.name: b.lit != null};
  BuddyChatRow row(WidgetTester t, String name) =>
      t.widgetList<BuddyChatRow>(find.byType(BuddyChatRow)).singleWhere((r) => r.name == name);
  Finder spoken(Pattern s) => find.bySemanticsLabel(s);
  int reads(String what) => FakeSupabaseInstance.targets.where((x) => x == what).length;

  void expectKnown(WidgetTester t, {bool sam = true}) {
    expect(tents(t), {'Sam': sam, 'Alex': false});
    expect(row(t, 'Sam').buddyIn, sam);
    expect(row(t, 'Alex').buddyIn, isFalse);
    expect(t.widget<BuddiesHeadline>(find.byType(BuddiesHeadline)).count, sam ? 1 : 0);
    expect(spoken(RegExp('^${sam ? 1 : 0} of 2 buddies are in today')), findsOneWidget);
  }

  /// Names, and not a word about who is in.
  void expectUnknown(WidgetTester t) {
    expect(tents(t), isEmpty);
    expect(find.byType(BuddiesHeadline), findsNothing);
    expect(find.byType(PairRing), findsNothing);
    expect(find.text('Sam'), findsOneWidget);
    expect(find.text('Alex'), findsOneWidget);
    expect(spoken('Could not check who is in today.'), findsOneWidget);
    expect(spoken(RegExp("checked in yet|not in yet|are in today")), findsNothing);
    expect(find.text('Streak at risk'), findsNothing);
  }

  group('not known who is in', () {
    for (final read in ['daily_team_checkins', 'are_on_break_today', 'get_user_streaks']) {
      testWidgets('$read fails: nobody is drawn as not in, and it is not saved', (t) async {
        down = {read};
        now = DateTime(2026, 12, 30, 19); // a chip would show from 18:00
        await pump(t);
        expectUnknown(t);
        final keys = (await SharedPreferences.getInstance()).getKeys();
        expect(keys.where((k) => k.endsWith('friends')), hasLength(1));
        expect(keys.where((k) => k.endsWith('friends_today')), isEmpty);
        expect(tabRefresh[AppTab.friends]!.lastLoaded, isNull, reason: 'the next show asks again');
        down = {};
        refreshNow({AppTab.friends});
        await t.pumpAndSettle();
        expectKnown(t);
      });

      testWidgets('$read fails later the same day: what was read before stays', (t) async {
        await pump(t);
        down = {read};
        refreshNow({AppTab.friends});
        await t.pumpAndSettle();
        expectKnown(t);
        expect(row(t, 'Sam').streak, 14);
        expect(find.byType(CoachMaxChatRow), findsOneWidget);
      });
    }

    testWidgets('a buddy who is new since then: not known, also after a start without internet', (t) async {
      await pump(t);
      buddies[_kim] = 'Kim';
      down = {'daily_team_checkins'};
      refreshNow({AppTab.friends});
      await t.pumpAndSettle();
      expectUnknown(t);
      expect(find.text('Kim'), findsOneWidget);
      down = {'*'};
      await restart(t);
      expectUnknown(t);
      expect(find.text('Kim'), findsOneWidget);
    });

    testWidgets('a buddy who is gone since then: the others stay as they were', (t) async {
      await pump(t);
      buddies.remove(_alex);
      down = {'daily_team_checkins'};
      refreshNow({AppTab.friends});
      await t.pumpAndSettle();
      expect(tents(t), {'Sam': true});
    });

    testWidgets('while it loads it says "checking", not "could not"', (t) async {
      await pump(t);
      now = now.add(const Duration(days: 1));
      gate = Completer();
      await restart(t);
      expect(spoken('Checking who is in today.'), findsOneWidget);
      gate!.complete();
      await t.pumpAndSettle();
      expectKnown(t);
    });
  });

  group('without internet', () {
    testWidgets('the same day: everything as it was saved', (t) async {
      inToday = {_sam, _me};
      await pump(t);
      final before = row(t, 'Sam');
      down = {'*'};
      await restart(t);
      expectKnown(t);
      final after = row(t, 'Sam');
      expect((after.streak, after.meIn, after.buddyColor), (14, true, const Color(0xFF3366FF)));
      expect(after.meColor, before.meColor);
      expect(find.byType(CoachMaxChatRow), findsOneWidget);
    });

    testWidgets('the next day: the buddies, but not who was in yesterday', (t) async {
      await pump(t);
      down = {'*'};
      now = DateTime(2026, 12, 31, 8);
      await restart(t);
      expectUnknown(t);
      expect(find.byType(CoachMaxChatRow), findsOneWidget);
    });

    testWidgets('more than three days later nothing old is shown', (t) async {
      await pump(t);
      down = {'*'};
      now = DateTime(2027, 1, 3, 8);
      await restart(t);
      expect(find.text("Couldn't load your buddies"), findsOneWidget);
    });

    testWidgets('the last buddy removed: not back on the next start', (t) async {
      await pump(t);
      buddies = {};
      refreshNow({AppTab.friends});
      await t.pumpAndSettle();
      expect(find.text('A streak needs two.'), findsOneWidget);
      down = {'*'};
      await restart(t);
      expect(find.text('Sam'), findsNothing);
      expect(find.text("Couldn't load your buddies"), findsOneWidget);
    });

    testWidgets('built before midnight, first seen after it: not who was in yesterday', (t) async {
      now = DateTime(2026, 12, 30, 23);
      await pump(t);
      down = {'*'};
      shownTab.value = AppTab.schedule;
      await restart(t);
      now = DateTime(2026, 12, 31, 8);
      shownTab.value = AppTab.friends;
      await t.pumpAndSettle(const Duration(seconds: 1));
      expectUnknown(t);
    });

    testWidgets('a copy saved by the version before: the names, until a load', (t) async {
      SharedPreferences.setMockInitialValues({
        'sc1:$_me:friends':
            '{"v":1,"owner":"$_me","savedAt":${now.toUtc().millisecondsSinceEpoch},"date":"2026-12-30","zone":null,'
                '"data":{"friends":[{"id":"$_sam","display_name":"Sam"},{"id":"$_alex","display_name":"Alex"}],'
                '"checkedIn":[],"onBreak":[],"nudged":[]}}',
      });
      down = {'*'};
      await pump(t);
      expectUnknown(t);
    });

    testWidgets('a chat opened then has no ring', (t) async {
      down = {'daily_team_checkins'};
      await pump(t);
      await t.tap(find.text('Sam'));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(find.byType(ChatThreadPage), findsOneWidget);
      expect(find.descendant(of: find.byType(ChatThreadPage), matching: find.byType(PairRing)), findsNothing);
      await t.pageBack();
      await t.pumpAndSettle();
    });
  });

  testWidgets('one read says in: the tent, the ring and the number all do', (t) async {
    final base = FakeSupabaseInstance.reply;
    FakeSupabaseInstance.reply = (r) => r.url.pathSegments.last == 'daily_team_checkins' ? [] : base(r);
    await pump(t);
    expectKnown(t);
  });

  testWidgets('requests that could not be read: the badge stays', (t) async {
    requests = 2;
    await pump(t);
    expect(find.byTooltip('Add buddies, 2 requests waiting'), findsOneWidget);
    down = {'requests'};
    refreshNow({AppTab.friends});
    await t.pumpAndSettle();
    expect(find.byTooltip('Add buddies, 2 requests waiting'), findsOneWidget);
    down = {};
    requests = 0;
    refreshNow({AppTab.friends});
    await t.pumpAndSettle();
    expect(find.byTooltip('Add buddies & requests'), findsOneWidget);
  });

  testWidgets('Invite a buddy under the list is read out as a button', (t) async {
    await pump(t);
    expect(t.getSemantics(find.text('Invite a buddy')).flagsCollection.isButton, isTrue);
  });

  group('while the tab is open', () {
    testWidgets('a live check-in: the tent, the number and the row follow', (t) async {
      inToday = {};
      await pump(t);
      expectKnown(t, sam: false);
      inToday = {_sam};
      refreshNow({AppTab.friends}); // what Home does with it (home_unchanged_test)
      await t.pumpAndSettle();
      expectKnown(t);
    });

    testWidgets('ten at once: one more load after the one that runs, not ten', (t) async {
      await pump(t);
      gate = Completer();
      FakeSupabaseInstance.calls.clear();
      for (var i = 0; i < 10; i++) {
        refreshNow({AppTab.friends});
      }
      await t.pump();
      expect(reads('get_user_streaks'), 1);
      gate!.complete();
      await t.pumpAndSettle();
      expect(reads('get_user_streaks'), 2);
    });

    testWidgets('a load that hangs gives up after 30 seconds, and the next one works', (t) async {
      await pump(t);
      gate = Completer();
      refreshNow({AppTab.friends});
      await t.pump(const Duration(seconds: 31));
      gate = null;
      inToday = {};
      refreshNow({AppTab.friends});
      await t.pumpAndSettle();
      expectKnown(t, sam: false);
    });

    testWidgets('midnight: yesterday is gone at once, one load fills in today', (t) async {
      now = DateTime(2026, 12, 30, 23, 58);
      await pump(t);
      FakeSupabaseInstance.calls.clear();
      gate = Completer();
      now = DateTime(2026, 12, 30, 23, 59);
      await t.pump(const Duration(minutes: 1));
      expect(FakeSupabaseInstance.calls, isEmpty);
      expectKnown(t);

      now = DateTime(2026, 12, 31);
      inToday = {};
      await t.pump(const Duration(minutes: 1));
      await t.pump();
      expect(tents(t), isEmpty);
      expect(spoken('Checking who is in today.'), findsOneWidget);
      gate!.complete();
      await t.pumpAndSettle();
      expectKnown(t, sam: false);
      expect(reads('get_user_streaks'), 1);
      expect(
          FakeSupabaseInstance.calls
              .singleWhere((c) => c.url.pathSegments.last == 'daily_team_checkins')
              .url
              .queryParameters['check_in_date'],
          'eq.2026-12-31');
    });

    testWidgets('midnight without internet: not known, asked once and not every minute', (t) async {
      now = DateTime(2026, 12, 30, 23, 59);
      await pump(t);
      down = {'*'};
      now = DateTime(2026, 12, 31);
      await t.pump(const Duration(minutes: 1));
      await t.pumpAndSettle();
      expectUnknown(t);
      FakeSupabaseInstance.calls.clear();
      for (var i = 1; i < 6; i++) {
        now = DateTime(2026, 12, 31, 0, i);
        await t.pump(const Duration(minutes: 1));
      }
      expect(FakeSupabaseInstance.calls, isEmpty);
    });

    testWidgets('a load asked before midnight that lands after it counts for nothing', (t) async {
      now = DateTime(2026, 12, 30, 23, 59);
      await pump(t);
      gate = Completer();
      refreshNow({AppTab.friends});
      await t.pump();
      now = DateTime(2026, 12, 31);
      FakeSupabaseInstance.calls.clear();
      gate!.complete();
      inToday = {};
      await t.pumpAndSettle();
      expectKnown(t, sam: false);
      expect(
          FakeSupabaseInstance.calls
              .lastWhere((c) => c.url.pathSegments.last == 'daily_team_checkins')
              .url
              .queryParameters['check_in_date'],
          'eq.2026-12-31');
    });

    testWidgets('... and when the load after it fails: not known, not yesterday', (t) async {
      now = DateTime(2026, 12, 30, 23, 59);
      await pump(t);
      gate = Completer();
      refreshNow({AppTab.friends});
      await t.pump();
      now = DateTime(2026, 12, 31);
      down = {'friendships'}; // the one that waits was asked before
      gate!.complete();
      await t.pumpAndSettle(const Duration(seconds: 1));
      expectUnknown(t);
    });
  });

  group('the minute check', () {
    /// Pumps a minute and says whether anything was drawn for it.
    Future<bool> draws(WidgetTester t) async {
      final before = t.widget(find.byType(BuddiesLayout));
      await t.pump(const Duration(minutes: 1));
      await t.pump();
      return !identical(before, t.widget(find.byType(BuddiesLayout)));
    }

    testWidgets('18:00 brings the chip: drawn once, nothing read; no other minute draws', (t) async {
      now = DateTime(2026, 12, 30, 17, 58);
      await pump(t);
      FakeSupabaseInstance.calls.clear();
      now = DateTime(2026, 12, 30, 17, 59);
      expect(await draws(t), isFalse);
      expect(find.text('Streak at risk'), findsNothing);
      now = DateTime(2026, 12, 30, 18);
      expect(await draws(t), isTrue);
      expect(find.text('Streak at risk'), findsWidgets);
      now = DateTime(2026, 12, 30, 18, 1);
      expect(await draws(t), isFalse);
      expect(FakeSupabaseInstance.calls, isEmpty);
    });

    testWidgets('no buddies: 18:00 passes, and no minute after it draws', (t) async {
      FakeSupabaseInstance.reply = (_) => [];
      now = DateTime(2026, 12, 30, 18, 5);
      await pump(t);
      expect(await draws(t), isFalse);
      expect(await draws(t), isFalse);
    });

    for (final (name, leave, back) in <(String, Future<void> Function(WidgetTester), Future<void> Function(WidgetTester))>[
      (
        'another tab',
        (t) async => shownTab.value = AppTab.dashboard,
        (t) async => shownTab.value = AppTab.friends,
      ),
      (
        'a page over it',
        (t) async {
          unawaited(t
              .state<NavigatorState>(find.byType(Navigator))
              .push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('over')))));
          await t.pumpAndSettle();
        },
        (t) async {
          t.state<NavigatorState>(find.byType(Navigator)).pop();
          await t.pumpAndSettle();
        },
      ),
      (
        'the app in the background',
        (t) async => [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]
            .forEach(t.binding.handleAppLifecycleStateChanged),
        (t) async => [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]
            .forEach(t.binding.handleAppLifecycleStateChanged),
      ),
    ]) {
      testWidgets('$name: it stands still over midnight, and back it is right at once', (t) async {
        shownTab.value = AppTab.friends;
        now = DateTime(2026, 12, 30, 23, 59);
        await pump(t);
        await leave(t);
        await t.pump();
        FakeSupabaseInstance.calls.clear();
        now = DateTime(2026, 12, 31, 8);
        await t.pump(const Duration(minutes: 3));
        expect(FakeSupabaseInstance.calls, isEmpty);
        inToday = {};
        await back(t);
        await t.pump();
        await t.pumpAndSettle();
        expectKnown(t, sam: false);
        await t.pump(const Duration(seconds: 1));
        await t.pumpAndSettle();
      });
    }
  });
}
