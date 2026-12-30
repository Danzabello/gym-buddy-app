import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:gym_buddy_app/theme/accent_theme_provider.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/home/buddies_chats.dart';
import 'package:gym_buddy_app/home/buddies_layout.dart';
import 'package:gym_buddy_app/home/buddy_scene.dart';
import 'package:gym_buddy_app/home/buddy_scene_logic.dart';
import 'package:gym_buddy_app/home/scene_colors.dart';
import 'package:gym_buddy_app/home_screen.dart' show GymBuddyNavBar;
import 'package:gym_buddy_app/pages/chat_thread_page.dart';
import 'package:gym_buddy_app/services/chat_service.dart' show ChatService, buddiesUnread;
import 'package:gym_buddy_app/services/tab_refresh.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:gym_buddy_app/widgets/buddy_chat_row.dart';
import 'package:gym_buddy_app/widgets/friends_page_modern.dart';
import 'package:gym_buddy_app/widgets/pair_ring.dart';
import 'package:gym_buddy_app/widgets/profile_view_dialog.dart';
import 'package:gym_buddy_app/widgets/schedule_workout_sheet.dart';
import 'package:gym_buddy_app/widgets/zero_buddies_view.dart';

import 'support/fake_supabase_instance.dart';

const _me = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const _sam = 'bbbbbbbb-0001-4aaa-8aaa-aaaaaaaaaaaa'; // checked in, I am not
const _alex = 'bbbbbbbb-0002-4aaa-8aaa-aaaaaaaaaaaa'; // nobody in
const _jo = 'bbbbbbbb-0003-4aaa-8aaa-aaaaaaaaaaaa'; // on break
const _coach = '00000000-0000-0000-0000-000000000001';

Map<String, dynamic> _team(String id, String buddy, String name, int streak, List<String> inToday) => {
      'team_id': 't$id',
      'streak_id': 's$id',
      'team_name': 'Team $id',
      'team_emoji': 'x',
      'current_streak': streak,
      'best_streak': streak,
      'is_coach_max_team': buddy == _coach,
      'members': [
        {'user_id': _me, 'display_name': 'Me'},
        {'user_id': buddy, 'display_name': name},
      ],
      'today_check_ins': [
        for (final u in inToday) {'user_id': u, 'checked_in_at': '2026-12-09T09:00:00Z'},
      ],
    };

/// The fake server: three buddies, Coach Max's team, Sam in today, Jo on a
/// break. Chat (flag on only): Jo's chat has my message an hour before [now],
/// Sam's has his unread one three hours before; Alex's is empty.
Object? _server(http.Request req) => _serverWith()(req);

Object? Function(http.Request) _serverWith({
  DateTime? now,
  bool samBothIn = false,
  String alexName = 'Alex',
}) => (req) {
  final q = req.url.queryParameters;
  final at = now ?? DateTime(2026, 12, 9, 12);
  String ago(int h) => at.subtract(Duration(hours: h)).toUtc().toIso8601String();
  final messages = [
    {'friendship_id': 'f3', 'sender_id': _me, 'recipient_id': _jo, 'created_at': ago(1)},
    {'friendship_id': 'f1', 'sender_id': _sam, 'recipient_id': _me, 'created_at': ago(3)},
  ];
  switch (req.url.pathSegments.last) {
    case 'chat_messages':
      if (q['select']!.contains('sender_id')) {
        return [for (final m in messages) if (m['recipient_id'] == _me) m];
      }
      return [for (final m in messages) {'friendship_id': m['friendship_id'], 'created_at': m['created_at']}];
    case 'user_inventory':
      return [
        {'user_id': _sam, 'shop_items': {'color_hex': '#3366FF'}},
      ];
    case 'friendships':
      if (q['status'] == 'eq.pending') return [];
      return [
        {'id': 'f1', 'user_id': _me, 'friend_id': _sam, 'status': 'accepted'},
        {'id': 'f2', 'user_id': _alex, 'friend_id': _me, 'status': 'accepted'},
        {'id': 'f3', 'user_id': _me, 'friend_id': _jo, 'status': 'accepted'},
      ];
    case 'user_profiles':
      return [
        {'id': _sam, 'display_name': 'Sam', 'avatar_id': null, 'avatar_border': null},
        {'id': _alex, 'display_name': alexName, 'avatar_id': null, 'avatar_border': null},
        {'id': _jo, 'display_name': 'Jo', 'avatar_id': null, 'avatar_border': null},
      ];
    case 'get_user_streaks':
      return [
        _team('c', _coach, 'Coach Max', 9, []),
        _team('1', _sam, 'Sam', 14, [_sam, if (samBothIn) _me]),
        _team('2', _alex, 'Alex', 3, []),
        _team('3', _jo, 'Jo', 5, []),
      ];
    case 'daily_team_checkins':
      return [
        {'user_id': _sam},
      ];
    case 'are_on_break_today':
      return [
        {'user_id': _jo, 'on_break': true},
      ];
    default:
      return [];
  }
};

Widget _host(Widget page) => ChangeNotifierProvider(
      create: (_) => AccentThemeProvider(),
      child: MaterialApp(
        theme: ThemeData(extensions: [AppColors.fromAccent(AccentPalette.emeraldInk)]),
        home: page,
      ),
    );

/// The owner's phone: the panel lies under the scene, and a wide screen has no
/// room for rows on it.
void _phone(WidgetTester t) {
  t.view.physicalSize = const Size(376, 835);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

/// Every semantics label on screen, in traversal order.
List<String> _labels(WidgetTester t) {
  final out = <String>[];
  void walk(SemanticsNode n) {
    if (n.label.isNotEmpty) out.add(n.label);
    n.visitChildren((c) {
      walk(c);
      return true;
    });
  }

  walk(t.getSemantics(find.byType(Scaffold).first));
  return out;
}

List<String?> _texts(WidgetTester t) => [for (final w in t.widgetList<Text>(find.byType(Text))) w.data];
List<IconData?> _icons(WidgetTester t) => [for (final w in t.widgetList<Icon>(find.byType(Icon))) w.icon];
List<double> _opacities(WidgetTester t) => [for (final w in t.widgetList<Opacity>(find.byType(Opacity))) w.opacity];

const _chatTables = {'chat_messages', 'chat_reads', 'user_inventory'};

void main() {
  setUpAll(() => FakeSupabaseInstance.init(_me));
  setUp(() {
    FakeSupabaseInstance.calls.clear();
    FakeSupabaseInstance.reply = _server;
    buddiesUnread.value = false;
    ChatService.session = null;
  });

  testWidgets('flag off: the Buddies tab is unchanged and reads no chat data', (t) async {
    final sem = t.ensureSemantics();
    await t.pumpWidget(_host(const FriendsPageModern(showChat: false)));
    await t.pumpAndSettle();

    // Recorded from the page before 6a touched it; only the invite copy moved.
    expect(_texts(t), [
      '1 / 3', 'CHECKED IN TODAY',
      'NOT CHECKED IN YET',
      '🦁', 'Alex', 'Not checked in today', 'Streak at risk',
      '🦁', 'Jo', 'Not checked in today', 'On break',
      'CHECKED IN TODAY',
      '🦁', 'Sam', 'Checked in today', 'On streak',
      'Invite a buddy',
    ]);
    expect(_icons(t), [
      Icons.person_add_outlined,
      Icons.notifications_rounded,
      Icons.shield,
      Icons.notifications_rounded,
      Icons.local_fire_department_rounded,
      Icons.chevron_right,
      Icons.add,
    ]);
    expect(_opacities(t), [0.5, 0.5, 1.0]);
    expect(_labels(t), [
      'Buddies',
      'Add buddies & requests',
      '1 / 3\nCHECKED IN TODAY',
      'NOT CHECKED IN YET',
      '🦁\nAlex\nNot checked in today\nStreak at risk',
      '🦁\nJo\nNot checked in today\nOn break',
      'CHECKED IN TODAY',
      '🦁\nSam\nChecked in today\nOn streak',
      'Invite a buddy',
    ]);
    expect(find.byKey(const ValueKey('buddyNavDot')), findsNothing);
    expect(FakeSupabaseInstance.targets,
        ['friendships', 'friendships', 'get_user_streaks', 'user_profiles', 'daily_team_checkins', 'buddy_nudges', 'are_on_break_today']);
    expect(FakeSupabaseInstance.targets.where(_chatTables.contains), isEmpty);
    sem.dispose();
  });

  group('Remove buddy', () {
    Future<void> removeAlex(WidgetTester t, Object? Function(http.Request) removeReply) async {
      _phone(t);
      FakeSupabaseInstance.reply =
          (req) => req.url.pathSegments.last == 'remove_friend' ? removeReply(req) : _server(req);
      await t.pumpWidget(_host(const FriendsPageModern()));
      await t.pumpAndSettle();
      await t.longPress(find.text('Alex'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.text('Remove buddy'));
      await t.tap(find.text('Remove buddy'));
      await t.pumpAndSettle();
      await t.tap(find.text('Remove'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(FakeSupabaseInstance.targets, contains('remove_friend'));
    }

    testWidgets('says Removed when the server removed them', (t) async {
      await removeAlex(t, (_) => true);
      expect(find.text('Removed Alex'), findsOneWidget);
      expect(find.textContaining("Couldn't remove"), findsNothing);
      await t.pump(const Duration(seconds: 5));
    });

    testWidgets('a refused removal says so and keeps the buddy, never Removed', (t) async {
      await removeAlex(
          t,
          (req) => http.Response('{"code":"23503","message":"violates foreign key constraint"}', 409,
              request: req, headers: {'content-type': 'application/json; charset=utf-8'}));
      expect(find.text("Couldn't remove Alex. Please try again."), findsOneWidget);
      expect(find.text('Removed Alex'), findsNothing);
      expect(find.text('Alex'), findsOneWidget);
      await t.pump(const Duration(seconds: 5));
    });
  });

  group('flag on', () {
    final noon = DateTime(2026, 12, 9, 12);
    final c = AppColors.fromAccent(AccentPalette.emeraldInk);

    Future<void> pumpChat(WidgetTester t, DateTime now, {bool samBothIn = false, String alexName = 'Alex'}) async {
      _phone(t);
      FakeSupabaseInstance.reply = _serverWith(now: now, samBothIn: samBothIn, alexName: alexName);
      await t.pumpWidget(_host(FriendsPageModern(showChat: true, now: () => now)));
      await t.pumpAndSettle();
    }

    Finder rowOf(String name) => find.ancestor(of: find.text(name), matching: find.byType(BuddyChatRow));
    List<String> names(WidgetTester t) => [for (final r in t.widgetList<BuddyChatRow>(find.byType(BuddyChatRow))) r.name];

    testWidgets('tap a buddy: the thread opens; back closes it and reloads unread and order', (t) async {
      var left = 0;
      ChatService.session = ChatService(join: (_, __, ___) => () => left++);
      final base = _serverWith(now: noon);
      FakeSupabaseInstance.reply = (req) => req.url.pathSegments.last == 'get_chat_messages'
          ? {
              'server_now': noon.toUtc().toIso8601String(),
              'is_buddy': true,
              'conversation_id': 'f1',
              'buddy_last_read_at': null,
              'blocked_by_me': false,
              'messages': [],
            }
          : base(req);
      await t.pumpWidget(_host(FriendsPageModern(showChat: true, now: () => noon)));
      await t.pumpAndSettle();
      await t.tap(find.text('Sam'));
      await t.pumpAndSettle();
      expect(find.byType(ChatThreadPage), findsOneWidget);
      expect(t.widget<ChatThreadPage>(find.byType(ChatThreadPage)).thread.buddyId, _sam);
      expect(FakeSupabaseInstance.targets, contains('get_chat_messages'));

      int count(String x) => FakeSupabaseInstance.targets.where((y) => y == x).length;
      final (reads, msgs) = (count('chat_reads'), count('chat_messages'));
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      expect(find.byType(ChatThreadPage), findsNothing);
      expect(left, 1, reason: 'the thread closed on pop');
      expect((count('chat_reads'), count('chat_messages')), (reads + 1, msgs + 2),
          reason: 'unread (row and nav dot) and newest-message order reloaded');
    });

    testWidgets('block: calls block_buddy, leaves the thread, and the reloaded list has lost them', (t) async {
      ChatService.session = ChatService(join: (_, __, ___) => () {});
      final base = _serverWith(now: noon);
      var blocked = false;
      FakeSupabaseInstance.reply = (req) {
        final reply = base(req);
        switch (req.url.pathSegments.last) {
          case 'get_chat_messages':
            return {
              'server_now': noon.toUtc().toIso8601String(),
              'is_buddy': true,
              'conversation_id': 'f1',
              'buddy_last_read_at': null,
              'blocked_by_me': false,
              'messages': [],
            };
          case 'block_buddy':
            return blocked = true;
          case 'friendships' when blocked:
            return [for (final f in reply as List) if (f['friend_id'] != _sam) f];
          case 'user_profiles' when blocked:
            return [for (final p in reply as List) if (p['id'] != _sam) p];
        }
        return reply;
      };
      await t.pumpWidget(_host(FriendsPageModern(showChat: true, now: () => noon)));
      await t.pumpAndSettle();
      await t.tap(find.text('Sam'));
      await t.pumpAndSettle();

      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await tap(find.byIcon(Icons.more_horiz_rounded));
      await tap(find.text('View profile'));
      expect(find.byType(ProfileViewDialog), findsOneWidget);
      Navigator.of(t.element(find.byType(ProfileViewDialog))).pop();
      await t.pumpAndSettle();

      await tap(find.byIcon(Icons.more_horiz_rounded));
      await tap(find.text('Block Sam'));
      tabRefresh[AppTab.dashboard]!.stale = false;
      tabRefresh[AppTab.schedule]!.stale = false;
      await tap(find.text('Block and remove'));
      expect(blocked, isTrue);
      expect(find.byType(ChatThreadPage), findsNothing);
      expect(find.text("Blocked. They're no longer your buddy."), findsOneWidget);
      expect(names(t), unorderedEquals(['Jo', 'Alex']));
      expect(tabRefresh[AppTab.dashboard]!.stale, isTrue, reason: 'the shared streak is gone there too');
      expect(tabRefresh[AppTab.schedule]!.stale, isTrue, reason: 'so are our workouts');
    });

    group('chat options on the page', () {
      late Completer<Object?> answer;
      var removed = false;

      Future<void> tap(WidgetTester t, String text) async {
        await t.ensureVisible(find.text(text));
        await t.tap(find.text(text));
        await t.pumpAndSettle();
      }

      /// Sam's chat with its options open. remove_friend waits for [answer].
      Future<void> openOptions(WidgetTester t) async {
        _phone(t);
        answer = Completer();
        removed = false;
        ChatService.session = ChatService(join: (_, __, ___) => () {});
        final base = _serverWith(now: noon);
        FakeSupabaseInstance.reply = (req) {
          final reply = base(req);
          switch (req.url.pathSegments.last) {
            case 'get_chat_messages':
              return {
                'server_now': noon.toUtc().toIso8601String(),
                'is_buddy': true,
                'conversation_id': 'f1',
                'buddy_last_read_at': null,
                'blocked_by_me': false,
                'messages': [],
              };
            case 'remove_friend':
              return answer.future;
            case 'friendships' when removed:
              return [for (final f in reply as List) if (f['friend_id'] != _sam) f];
            case 'user_profiles' when removed:
              return [for (final p in reply as List) if (p['id'] != _sam) p];
          }
          return reply;
        };
        await t.pumpWidget(_host(FriendsPageModern(showChat: true, now: () => noon)));
        await t.pumpAndSettle();
        await tap(t, 'Sam');
        await t.tap(find.byIcon(Icons.more_horiz_rounded));
        await t.pumpAndSettle();
      }

      int asked() => FakeSupabaseInstance.targets.where((x) => x == 'remove_friend').length;

      testWidgets('Invite to workout opens the schedule sheet with this buddy', (t) async {
        await openOptions(t);
        // The schedule sheet's date and time do not fit in the wide test font.
        t.view.physicalSize = const Size(600, 835);
        await t.pumpAndSettle();
        await tap(t, 'Invite to workout');
        final sheet = t.widget<ScheduleWorkoutSheet>(find.byType(ScheduleWorkoutSheet));
        expect((sheet.preSelectedBuddyId, sheet.preSelectedBuddyName), (_sam, 'Sam'));
        expect(find.byType(ChatThreadPage), findsOneWidget);
      });

      testWidgets('Remove buddy: asks first; Cancel sends nothing and the chat stays', (t) async {
        await openOptions(t);
        await tap(t, 'Remove buddy');
        expect(find.text('Are you sure you want to remove Sam?'), findsOneWidget);
        await tap(t, 'Cancel');
        expect(asked(), 0);
        expect(find.byType(ChatThreadPage), findsOneWidget);
      });

      testWidgets('Remove buddy: once removed the chat closes and the list has lost them', (t) async {
        await openOptions(t);
        tabRefresh[AppTab.dashboard]!.stale = false;
        await tap(t, 'Remove buddy');
        await tap(t, 'Remove');
        expect(find.byType(ChatThreadPage), findsOneWidget, reason: 'not before the server answered');
        // Something opened over the chat meanwhile goes with it.
        await t.tap(find.byIcon(Icons.more_horiz_rounded));
        await t.pumpAndSettle();
        removed = true;
        answer.complete(true);
        await t.pumpAndSettle();
        expect(asked(), 1);
        expect(find.byType(BottomSheet), findsNothing);
        expect(find.byType(ChatThreadPage), findsNothing);
        expect(find.text('Removed Sam'), findsOneWidget);
        expect(names(t), unorderedEquals(['Jo', 'Alex']));
        expect(tabRefresh[AppTab.dashboard]!.stale, isTrue);
      });

      testWidgets('Remove buddy, then back before the answer: the list still loses them', (t) async {
        await openOptions(t);
        await tap(t, 'Remove buddy');
        await tap(t, 'Remove');
        await t.tap(find.byType(BackButton));
        await t.pumpAndSettle();
        expect(names(t), contains('Sam'));
        removed = true;
        answer.complete(true);
        await t.pumpAndSettle();
        expect(names(t), unorderedEquals(['Jo', 'Alex']));
        expect(find.byType(FriendsPageModern), findsOneWidget);
        expect(find.text('Removed Sam'), findsOneWidget);
      });

      testWidgets('a refused removal says so and the chat stays', (t) async {
        await openOptions(t);
        await tap(t, 'Remove buddy');
        await tap(t, 'Remove');
        answer.completeError(Exception('down'));
        await t.pumpAndSettle();
        expect(find.text("Couldn't remove Sam. Please try again."), findsOneWidget);
        expect(find.byType(ChatThreadPage), findsOneWidget);
      });
    });

    testWidgets('Coach Max row: a short coming-soon toast, nothing opens', (t) async {
      await pumpChat(t, noon);
      await t.ensureVisible(find.text('Coach Max'));
      await t.tap(find.text('Coach Max'));
      await t.pump();
      expect(find.text('Chat with Coach Max is coming soon'), findsOneWidget);
      expect(find.byType(ChatThreadPage), findsNothing);
      await t.pump(const Duration(seconds: 5));
    });

    testWidgets('one list: unread, then newest message, then the others, Coach Max last', (t) async {
      await pumpChat(t, noon);
      // Sam's message is unread, so he is before Jo's newer one; Alex has none.
      expect(names(t), ['Sam', 'Jo', 'Alex']);
      final lastBuddy = t.getTopLeft(rowOf('Alex')).dy;
      expect(t.getTopLeft(find.byType(CoachMaxChatRow)).dy, greaterThan(lastBuddy));
      expect(find.text('AI coach · always on'), findsOneWidget);
      // D53: no section labels, no check-in text.
      for (final gone in ['NOT CHECKED IN YET', 'CHECKED IN TODAY', 'Not checked in today', 'Checked in today', 'Not checked in yet']) {
        expect(find.text(gone), findsNothing, reason: gone);
      }
      expect(find.text('Invite a buddy'), findsOneWidget);
    });

    testWidgets('pairs with no message: who trained together last, then by name', (t) async {
      _phone(t);
      FakeSupabaseInstance.reply = (req) {
        final reply = _serverWith(now: noon)(req);
        return switch (req.url.pathSegments.last) {
          'chat_messages' => [],
          'get_user_streaks' => [
              for (final Map<String, dynamic> s in reply as List)
                {...s, if (s['streak_id'] == 's1') 'last_workout_date': '2026-12-08'},
            ],
          _ => reply,
        };
      };
      await t.pumpWidget(_host(FriendsPageModern(showChat: true, now: () => noon)));
      await t.pumpAndSettle();
      expect(names(t), ['Sam', 'Alex', 'Jo']);
    });

    testWidgets('the unread dot shows only beside a buddy with unread messages', (t) async {
      await pumpChat(t, noon);
      final dot = find.byKey(const ValueKey('unreadDot'));
      expect(find.descendant(of: rowOf('Sam'), matching: dot), findsOneWidget);
      expect(find.descendant(of: rowOf('Jo'), matching: dot), findsNothing, reason: 'my own message is not unread');
      expect(find.descendant(of: rowOf('Alex'), matching: dot), findsNothing);
      expect(find.descendant(of: find.byType(CoachMaxChatRow), matching: dot), findsNothing);
      expect(buddiesUnread.value, isTrue);
    });

    testWidgets('"New message" when unread, else "Tap to chat"', (t) async {
      await pumpChat(t, noon);
      expect(find.descendant(of: rowOf('Sam'), matching: find.text('New message')), findsOneWidget);
      expect(find.descendant(of: rowOf('Jo'), matching: find.text('Tap to chat')), findsOneWidget,
          reason: 'my own message is not new to me');
      expect(find.descendant(of: rowOf('Alex'), matching: find.text('Tap to chat')), findsOneWidget);
    });

    group('at-risk chip', () {
      final chip = find.byKey(const ValueKey('atRiskChip'));

      testWidgets('none before 18:00', (t) async {
        await pumpChat(t, DateTime(2026, 12, 9, 17, 59));
        expect(chip, findsNothing);
      });

      testWidgets('from 18:00 on pairs not both in; never on a break day', (t) async {
        await pumpChat(t, DateTime(2026, 12, 9, 18));
        expect(find.descendant(of: rowOf('Alex'), matching: chip), findsOneWidget);
        expect(find.descendant(of: rowOf('Sam'), matching: chip), findsOneWidget, reason: 'Sam is in, I am not');
        expect(find.descendant(of: rowOf('Jo'), matching: chip), findsNothing, reason: 'on break');
      });

      testWidgets('18:00 is in the user\'s own zone, not the device\'s', (t) async {
        tzdata.initializeTimeZones();
        addTearDown(() => profileZone = null);
        final noonUtc = DateTime.utc(2026, 12, 9, 12);
        profileZone = tz.getLocation('Asia/Tokyo'); // 21:00 there
        await pumpChat(t, noonUtc);
        expect(find.descendant(of: rowOf('Alex'), matching: chip), findsOneWidget);
        profileZone = tz.getLocation('Pacific/Auckland'); // 01:00 there
        await t.pumpWidget(_host(FriendsPageModern(key: UniqueKey(), showChat: true, now: () => noonUtc)));
        await t.pumpAndSettle();
        expect(chip, findsNothing);
      });

      testWidgets('none once both are in', (t) async {
        await pumpChat(t, DateTime(2026, 12, 9, 18), samBothIn: true);
        expect(find.descendant(of: rowOf('Sam'), matching: chip), findsNothing);
      });
    });

    testWidgets('ring inputs: halves, streak and each owner\'s ring colour', (t) async {
      await pumpChat(t, noon);
      final sam = t.widget<PairRing>(find.descendant(of: rowOf('Sam'), matching: find.byType(PairRing)));
      expect((sam.meIn, sam.buddyIn, sam.streak, sam.ended, sam.size), (false, true, 14, false, 44.0));
      expect(sam.buddyColor, const Color(0xFF3366FF));
      expect(sam.meColor, c.avatarRing, reason: 'nothing equipped is the Default ring');
    });

    testWidgets('spoken labels: one item per row, the ring, the dot, Coach Max', (t) async {
      final sem = t.ensureSemantics();
      await pumpChat(t, DateTime(2026, 12, 9, 18));
      expect(
          find.bySemanticsLabel('Sam. Streak 14 days. You haven\'t checked in yet. Sam is in. '
              'Streak at risk. New message.'),
          findsOneWidget);
      expect(find.bySemanticsLabel('Jo. Streak 5 days. Neither of you has checked in yet. On break. Tap to chat.'),
          findsOneWidget);
      expect(find.bySemanticsLabel('Coach Max. AI coach, always on.'), findsOneWidget);
      final ring = t.widget<PairRing>(find.descendant(of: rowOf('Sam'), matching: find.byType(PairRing)));
      expect(ring.semanticLabel, "Streak 14 days. You haven't checked in yet. Sam is in.");
      expect(pairRingLabel('Sam', 14, meIn: true, buddyIn: false), "Streak 14 days. You're in. Sam hasn't checked in yet.");
      expect(pairRingLabel('Sam', 1, meIn: true, buddyIn: true), "Streak 1 day. You're both in.");
      expect(
          find.descendant(
              of: rowOf('Sam'),
              matching: find.byWidgetPredicate((w) => w is Semantics && w.properties.label == 'Unread messages')),
          findsOneWidget);
      sem.dispose();
    });

    testWidgets('largest text: no overflow, names cut to one line, the ring stays 44', (t) async {
      t.view.physicalSize = const Size(320, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      FakeSupabaseInstance.reply = _serverWith(now: DateTime(2026, 12, 9, 18), alexName: 'Alexandra Montgomery-Featherstonehaugh');
      await t.pumpWidget(_host(MediaQuery(
        data: const MediaQueryData(size: Size(320, 640), textScaler: TextScaler.linear(2)),
        child: FriendsPageModern(showChat: true, now: () => DateTime(2026, 12, 9, 18)),
      )));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      // The panel shows about one row at this size.
      await t.scrollUntilVisible(find.text('Alexandra Montgomery-Featherstonehaugh'), 50,
          scrollable: find.descendant(of: find.byType(BuddiesChats), matching: find.byType(Scrollable)).last);
      expect(t.takeException(), isNull);
      for (final r in t.widgetList<PairRing>(find.byType(PairRing))) {
        expect(r.size, 44);
      }
      for (final e in find.byType(PairRing).evaluate()) {
        expect(e.size, const Size(44, 44));
      }
      final name = t.widget<Text>(find.text('Alexandra Montgomery-Featherstonehaugh'));
      expect((name.maxLines, name.overflow), (1, TextOverflow.ellipsis));
      for (final r in find.byType(BuddyChatRow).evaluate()) {
        expect(r.size!.height, greaterThanOrEqualTo(48));
      }
    });

    testWidgets('dots are green and the chip gold, never the orange CTA colour', (t) async {
      await pumpChat(t, DateTime(2026, 12, 9, 18));
      final dot = t.widget<UnreadDot>(find.descendant(of: rowOf('Sam'), matching: find.byType(UnreadDot)));
      expect(dot.color, MidnightColors.unread);
      expect(dot.color, isNot(c.streakOrange));
      final chip = t.widget<Container>(find.byKey(const ValueKey('atRiskChip')).first);
      final border = (chip.decoration! as BoxDecoration).border! as Border;
      expect(border.top.color, c.warn);
      expect(border.top.color, isNot(c.streakOrange));
    });

    testWidgets('loading the list prints no buddy name and no message text', (t) async {
      final out = <String>[];
      final saved = debugPrint;
      debugPrint = (m, {wrapWidth}) => out.add(m ?? '');
      try {
        await runZoned(() => pumpChat(t, DateTime(2026, 12, 9, 18)),
            zoneSpecification: ZoneSpecification(print: (_, _, _, line) => out.add(line)));
      } finally {
        debugPrint = saved;
      }
      expect(out, isNotEmpty, reason: 'the capture works: the services log in debug');
      expect(find.text('Sam'), findsOneWidget, reason: 'the list did load');
      final printed = out.join('\n');
      for (final name in ['Sam', 'Alex', 'Jo']) {
        expect(RegExp('\\b$name\\b').hasMatch(printed), isFalse, reason: '$name was printed');
      }
      expect(FakeSupabaseInstance.calls.where((r) => r.url.pathSegments.last == 'chat_messages').map((r) => r.url.queryParameters['select']),
          everyElement(isNot(contains('body'))));
    });
  });

  group('search', () {
    tearDown(() => shownTab.value = null);

    Future<void> pumpSearch(WidgetTester t) async {
      shownTab.value = AppTab.friends;
      _phone(t);
      final base = _serverWith();
      FakeSupabaseInstance.reply = (req) => switch (req.url.pathSegments.last) {
            'user_profiles' => [
                for (final p in base(req) as List) {...p as Map, if (p['id'] == _alex) 'username': 'IronLift92'},
              ],
            'get_chat_messages' => {
                'server_now': DateTime(2026, 12, 9, 12).toUtc().toIso8601String(),
                'is_buddy': true,
                'conversation_id': 'f2',
                'buddy_last_read_at': null,
                'blocked_by_me': false,
                'messages': [],
              },
            _ => base(req),
          };
      ChatService.session = ChatService(join: (_, __, ___) => () {});
      await t.pumpWidget(_host(const FriendsPageModern()));
      await t.pumpAndSettle();
      await t.tap(find.byIcon(Icons.search));
      await t.pumpAndSettle();
    }

    List<String> names(WidgetTester t) =>
        [for (final r in t.widgetList<BuddyChatRow>(find.byType(BuddyChatRow))) r.name];

    testWidgets('the header button opens the panel with the field focused; it finds a username', (t) async {
      await pumpSearch(t);
      expect(find.text('Search all 3 buddies'), findsOneWidget);
      expect(t.testTextInput.isVisible, isTrue);
      expect(find.textContaining(RegExp('best buddies', caseSensitive: false)), findsNothing);
      await t.enterText(find.byType(TextField), 'ironlift');
      await t.pumpAndSettle();
      expect(names(t), ['Alex']);
    });

    testWidgets('back from a chat: the results are still there, the keyboard is not', (t) async {
      await pumpSearch(t);
      await t.enterText(find.byType(TextField), 'alex');
      await t.pumpAndSettle();
      await t.tap(find.byType(BuddyChatRow));
      await t.pumpAndSettle();
      expect(find.byType(ChatThreadPage), findsOneWidget);
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      expect(names(t), ['Alex']);
      expect(t.testTextInput.isVisible, isFalse);
    });

    testWidgets('leaving the tab puts the keyboard away', (t) async {
      await pumpSearch(t);
      shownTab.value = AppTab.dashboard;
      await t.pump();
      expect(t.testTextInput.isVisible, isFalse);
    });
  });

  group('showing the tab again', () {
    int chatReads() => FakeSupabaseInstance.targets.where(_chatTables.contains).length;

    Future<void> showAgain(WidgetTester t) async {
      shownTab.value = AppTab.dashboard;
      await t.pump();
      shownTab.value = AppTab.friends;
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
    }

    tearDown(() => shownTab.value = null);

    testWidgets('flag on: reloads unread and newest message', (t) async {
      final now = DateTime(2026, 12, 9, 12);
      FakeSupabaseInstance.reply = _serverWith(now: now);
      await t.pumpWidget(_host(FriendsPageModern(showChat: true, now: () => now)));
      await t.pumpAndSettle();
      final before = FakeSupabaseInstance.targets.where((x) => x == 'chat_messages').length;
      await showAgain(t);
      expect(FakeSupabaseInstance.targets.where((x) => x == 'chat_messages').length, before + 2);
    });

    testWidgets('flag off: still no chat reads', (t) async {
      await t.pumpWidget(_host(const FriendsPageModern(showChat: false)));
      await t.pumpAndSettle();
      await showAgain(t);
      expect(chatReads(), 0);
    });
  });

  group('zero buddies (board 14)', () {
    final c = AppColors.fromAccent(AccentPalette.emeraldInk);
    const body = "Add a buddy to start a streak together and chat. Messages disappear 24 hours after they're sent.";
    const coachNote = 'Coach Max (AI coach) is your streak partner until a buddy joins.';

    /// No accepted friendship, Coach Max's team as every account has.
    Object? Function(http.Request) zero({int requests = 0}) => (req) {
          final q = req.url.queryParameters;
          return switch (req.url.pathSegments.last) {
            'friendships' when q['status'] == 'eq.pending' => [
                for (var i = 0; i < requests; i++)
                  {
                    'id': 'p$i',
                    'user_id': _sam,
                    'friend_id': _me,
                    'status': 'pending',
                    'user_profiles': {'id': _sam, 'display_name': 'Sam', 'username': 'sam'},
                  },
              ],
            'get_user_streaks' => [_team('c', _coach, 'Coach Max', 9, [])],
            'create_invite' => null,
            _ => [],
          };
        };

    Future<void> pumpZero(WidgetTester t, {int requests = 0}) async {
      FakeSupabaseInstance.reply = zero(requests: requests);
      await t.pumpWidget(RepaintBoundary(child: _host(const FriendsPageModern(showChat: true))));
      await t.pumpAndSettle();
    }

    Future<void> tapOn(WidgetTester t, Finder f) async {
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.tap(f);
    }

    testWidgets('flag off: today\'s empty screen, and no chat data is read', (t) async {
      FakeSupabaseInstance.reply = zero(requests: 1);
      await t.pumpWidget(_host(const FriendsPageModern(showChat: false)));
      await t.pumpAndSettle();
      expect(find.byType(ZeroBuddiesView), findsNothing);
      expect(_texts(t), [
        '1',
        'No Gym Buddies Yet',
        'Tap the + button to find buddies,\nor invite someone who isn\'t on the app yet!',
        'Invite a Buddy',
      ]);
      expect(_icons(t), [Icons.person_add_outlined, Icons.group_add_rounded, Icons.link]);
      expect(FakeSupabaseInstance.targets.where(_chatTables.contains), isEmpty);
    });

    testWidgets('flag on, only Coach Max\'s team: this screen with its exact copy, no list', (t) async {
      await pumpZero(t);
      expect(FakeSupabaseInstance.targets, contains('get_user_streaks'));
      expect(find.byType(ZeroBuddiesView), findsOneWidget);
      for (final text in ['A streak needs two.', body, 'Invite a buddy', 'Find by username']) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(find.text(coachNote, findRichText: true), findsOneWidget);
      expect(find.byType(CoachMaxStillAvatar), findsOneWidget);
      expect(find.byType(CoachMaxChatRow), findsNothing);
      expect(find.byType(BuddyChatRow), findsNothing);
      expect(find.textContaining('waiting'), findsNothing);
      expect(find.textContaining(RegExp('friend', caseSensitive: false), findRichText: true), findsNothing);
      expect(find.byIcon(Icons.search), findsNothing, reason: 'nobody to search');
    });

    testWidgets('one buddy: the list, not this screen, and the header search is back', (t) async {
      FakeSupabaseInstance.reply = (req) {
        final reply = _serverWith()(req);
        return switch (req.url.pathSegments.last) {
          'friendships' || 'user_profiles' => (reply as List).take(1).toList(),
          _ => reply,
        };
      };
      await t.pumpWidget(_host(const FriendsPageModern(showChat: true)));
      await t.pumpAndSettle();
      expect(find.byType(ZeroBuddiesView), findsNothing);
      expect(find.byType(BuddyChatRow), findsOneWidget);
      expect(find.byIcon(Icons.search), findsOneWidget);
    });

    testWidgets('my lit tent and an empty one on the scene, no headline, spoken in order', (t) async {
      final sem = t.ensureSemantics();
      FakeSupabaseInstance.reply = zero();
      await t.pumpWidget(_host(const FriendsPageModern(showChat: true)));
      await t.pumpAndSettle();
      final scene = t.widget<BuddyScene>(find.byType(BuddyScene));
      expect(scene.stage, BuddyStage.none);
      expect(scene.buddies, [(name: '', lit: c.avatarRing, onBreak: false)]);
      expect(find.byType(BuddiesHeadline), findsNothing);
      expect(_labels(t), [
        'Buddies',
        'Add buddies & requests',
        'Your tent is lit. The empty one beside it is for your buddy.',
        'A streak needs two.',
        body,
        'Invite a buddy',
        'Find by username',
        coachNote,
      ]);
      sem.dispose();
    });

    testWidgets('Invite a buddy makes an invite link', (t) async {
      await pumpZero(t);
      await tapOn(t, find.text('Invite a buddy'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(FakeSupabaseInstance.targets, contains('create_invite'));
      expect(find.text('Search by username...'), findsNothing);
      await t.pump(const Duration(seconds: 12)); // the "no link" toast: no share sheet in a test
      await t.pumpAndSettle();
    });

    testWidgets('Find by username opens Add buddies; back reloads the tab', (t) async {
      _phone(t);
      await pumpZero(t);
      await tapOn(t, find.text('Find by username'));
      await t.pumpAndSettle();
      expect(find.text('Search by username...'), findsOneWidget);
      expect(FakeSupabaseInstance.targets, isNot(contains('create_invite')));
      FakeSupabaseInstance.reply = _serverWith(); // a request was accepted there
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      expect(find.byType(ZeroBuddiesView), findsNothing);
      expect(find.byType(BuddyChatRow), findsNWidgets(3));
    });

    testWidgets('waiting requests: a row with the count that opens Add buddies', (t) async {
      await pumpZero(t, requests: 1);
      final row = find.widgetWithText(OutlinedButton, '1 buddy request waiting');
      expect(t.getSize(row).height, greaterThanOrEqualTo(48));
      expect(t.getTopLeft(row).dy, lessThan(t.getTopLeft(find.text('Invite a buddy')).dy));
      await tapOn(t, row);
      await t.pumpAndSettle();
      expect(find.text('Buddy requests'), findsOneWidget);
      expect(find.text('Accept'), findsOneWidget);
    });

    testWidgets('waiting requests: plural', (t) async {
      await pumpZero(t, requests: 3);
      expect(find.text('3 buddy requests waiting'), findsOneWidget);
    });

    testWidgets('the Coach Max note does nothing when tapped', (t) async {
      await pumpZero(t);
      final before = FakeSupabaseInstance.calls.length;
      await tapOn(t, find.text(coachNote, findRichText: true));
      await t.pumpAndSettle();
      expect(find.byType(ZeroBuddiesView), findsOneWidget);
      expect(find.textContaining('coming soon'), findsNothing);
      expect(FakeSupabaseInstance.calls.length, before);
    });

    testWidgets('orange is painted on the Invite button and nowhere else', (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await pumpZero(t, requests: 2);
      final button = t.getRect(find.widgetWithText(FilledButton, 'Invite a buddy'));
      final boundary = t.renderObject<RenderRepaintBoundary>(find.byType(RepaintBoundary).first);
      final data = (await t.runAsync(() async {
        final image = await boundary.toImage();
        return image.toByteData(format: ui.ImageByteFormat.rawRgba);
      }))!;
      var (inside, outside) = (0, 0);
      final orange = c.streakOrange.toARGB32() & 0xFFFFFF;
      for (var i = 0; i < data.lengthInBytes; i += 4) {
        if (data.getUint32(i) >> 8 != orange) continue;
        final px = i ~/ 4;
        button.contains(Offset(px % 390 + 0.5, px ~/ 390 + 0.5)) ? inside++ : outside++;
      }
      expect(inside, greaterThan(5000));
      expect(outside, 0);
    });

    testWidgets('largest text (3.0) on 360 x 640: scrolls to the end, nothing overflows', (t) async {
      t.view.physicalSize = const Size(360, 640);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      FakeSupabaseInstance.reply = zero(requests: 3);
      await t.pumpWidget(_host(const MediaQuery(
        data: MediaQueryData(size: Size(360, 640), textScaler: TextScaler.linear(3)),
        child: FriendsPageModern(showChat: true),
      )));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      final scroll = t.state<ScrollableState>(
          find.descendant(of: find.byType(ZeroBuddiesView), matching: find.byType(Scrollable)));
      expect(scroll.position.maxScrollExtent, greaterThan(0));
      scroll.position.jumpTo(scroll.position.maxScrollExtent);
      await t.pump();
      // The last item clears the floating nav bar (62 px).
      expect(t.getRect(find.text(coachNote, findRichText: true)).bottom, lessThanOrEqualTo(640 - 62));
      for (final f in [find.byType(FilledButton), find.byType(OutlinedButton)]) {
        for (final e in f.evaluate()) {
          expect(e.size!.height, greaterThanOrEqualTo(48));
        }
      }
      expect(t.takeException(), isNull);
    });

    testWidgets('a first buddy: pulling down switches to the list', (t) async {
      _phone(t);
      await pumpZero(t);
      FakeSupabaseInstance.reply = _serverWith();
      await t.fling(find.byType(ZeroBuddiesView), const Offset(0, 300), 1000);
      await t.pumpAndSettle();
      expect(find.byType(ZeroBuddiesView), findsNothing);
      expect(find.byType(BuddyChatRow), findsNWidgets(3));
    });

    testWidgets('a first buddy: showing the tab again switches to the list', (t) async {
      _phone(t);
      addTearDown(() => shownTab.value = null);
      await pumpZero(t);
      expect(find.byType(ZeroBuddiesView), findsOneWidget);
      FakeSupabaseInstance.reply = _serverWith();
      shownTab.value = AppTab.dashboard;
      await t.pump();
      shownTab.value = AppTab.friends;
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(find.byType(ZeroBuddiesView), findsNothing);
      expect(find.byType(BuddyChatRow), findsNWidgets(3));
    });
  });

  group('Buddies nav dot', () {
    Future<void> pumpNav(WidgetTester t, {required bool showChat}) => t.pumpWidget(MaterialApp(
          theme: ThemeData(extensions: [AppColors.fromAccent(AccentPalette.emeraldInk)]),
          home: Scaffold(bottomNavigationBar: GymBuddyNavBar(selectedIndex: 2, onTabSelected: (_) {}, showChat: showChat)),
        ));
    final navDot = find.byKey(const ValueKey('buddyNavDot'));

    testWidgets('shows with unread messages, with its spoken label', (t) async {
      final sem = t.ensureSemantics();
      buddiesUnread.value = true;
      await pumpNav(t, showChat: true);
      expect(navDot, findsOneWidget);
      expect(find.bySemanticsLabel('Buddies, unread messages'), findsOneWidget);
      final dot = t.widget<UnreadDot>(find.descendant(of: navDot, matching: find.byType(UnreadDot)));
      final c = AppColors.fromAccent(AccentPalette.emeraldInk);
      expect((dot.color == c.successGreen, dot.color == c.streakOrange), (true, false));
      sem.dispose();
    });

    testWidgets('hides with nothing unread', (t) async {
      final sem = t.ensureSemantics();
      await pumpNav(t, showChat: true);
      expect(navDot, findsNothing);
      expect(find.bySemanticsLabel('Buddies'), findsOneWidget);
      buddiesUnread.value = true;
      await t.pump();
      expect(navDot, findsOneWidget);
      sem.dispose();
    });

    testWidgets('flag off: never, even with unread messages', (t) async {
      final sem = t.ensureSemantics();
      buddiesUnread.value = true;
      await t.pumpWidget(MaterialApp(
        theme: ThemeData(extensions: [AppColors.fromAccent(AccentPalette.emeraldInk)]),
        home: Scaffold(bottomNavigationBar: GymBuddyNavBar(selectedIndex: 2, onTabSelected: (_) {}, showChat: false)),
      ));
      expect(navDot, findsNothing);
      expect(find.bySemanticsLabel('Buddies'), findsOneWidget);
      sem.dispose();
    });
  });
}
