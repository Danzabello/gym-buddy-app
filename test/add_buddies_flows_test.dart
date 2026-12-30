import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/services/chat_service.dart' show ChatService;
import 'package:gym_buddy_app/theme/accent_theme_provider.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/friends_page_modern.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import 'support/fake_supabase_instance.dart';

/// What the Buddies tab asks of the server when you send, accept, decline or
/// remove. Written and passed before step 6 of the new look (30 Dec 2026), so
/// that it shows the look changed and the calls did not. The search asks a
/// database function since later that day.
const _me = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const _sam = 'bbbbbbbb-0001-4aaa-8aaa-aaaaaaaaaaaa';
const _kim = 'bbbbbbbb-0002-4aaa-8aaa-aaaaaaaaaaaa';

void main() {
  setUpAll(() => FakeSupabaseInstance.init(_me));

  // The server's state.
  var requests = <String>[]; // names
  var buddy = false; // Sam
  Map<String, dynamic>? between; // the row between me and Kim
  setUp(() {
    FakeSupabaseInstance.calls.clear();
    ChatService.session = null;
    requests = ['Sam'];
    buddy = false;
    between = null;
    FakeSupabaseInstance.reply = (req) {
      final q = req.url.queryParameters;
      switch (req.url.pathSegments.last) {
        case 'friendships' when req.method == 'GET':
          if (q['status'] == 'eq.accepted') {
            return [
              if (buddy) {'id': 'f1', 'user_id': _me, 'friend_id': _sam, 'status': 'accepted'},
            ];
          }
          if (q['status'] == 'eq.pending') {
            return [
              for (final name in requests)
                {
                  'id': 'p-$name',
                  'user_id': _sam,
                  'friend_id': _me,
                  'status': 'pending',
                  'user_profiles': {'id': _sam, 'display_name': name, 'username': name.toLowerCase()},
                },
            ];
          }
          if (q['id'] != null) return {'user_id': _sam, 'friend_id': _me};
          return [?between];
        case 'friendships' when req.method == 'PATCH':
          requests = [];
          buddy = true;
          return null;
        case 'friendships' when req.method == 'DELETE':
          requests = [];
          return null;
        case 'user_profiles':
          return [
            {'id': _sam, 'display_name': 'Sam', 'username': 'sam'},
          ];
        case 'search_usernames':
          return [
            {'id': _kim, 'display_name': 'Kim', 'username': 'kim_lifts', 'fitness_level': 'advanced'},
          ];
        case 'create_buddy_team':
          return {'team_id': 't1', 'streak_id': 's1', 'created': true};
        case 'remove_friend':
          buddy = false;
          return true;
        default:
          return [];
      }
    };
  });

  Future<void> pump(WidgetTester t) async {
    t.view.physicalSize = const Size(376, 835);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ChangeNotifierProvider(
      create: (_) => AccentThemeProvider(),
      child: MaterialApp(
        theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
        home: const FriendsPageModern(),
      ),
    ));
    await t.pumpAndSettle();
  }

  Future<void> openAdd(WidgetTester t) async {
    await pump(t);
    await t.tap(find.byIcon(Icons.person_add_outlined));
    await t.pumpAndSettle();
    FakeSupabaseInstance.calls.clear();
  }

  /// "GET friendships", or the name of the RPC, with the achievement it asks for.
  List<String> calls() => [
        for (final http.Request c in FakeSupabaseInstance.calls)
          c.url.pathSegments.contains('rpc')
              ? c.url.pathSegments.last +
                  (RegExp(r'"p_achievement_id":"(\w+)"').firstMatch(c.body)?.group(1)?.replaceFirst('', ' ') ?? '')
              : '${c.method} ${c.url.pathSegments.last}',
      ];

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.tap(f);
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
  }

  Future<void> toastsGone(WidgetTester t) async {
    await t.pump(const Duration(seconds: 6));
    await t.pumpAndSettle();
  }

  group('a request to somebody new', () {
    Future<void> add(WidgetTester t) async {
      await openAdd(t);
      await t.enterText(find.byType(TextField), 'kim_lifts');
      await t.pumpAndSettle();
      expect(calls(), ['search_usernames']);
      expect(FakeSupabaseInstance.calls.single.body, '{"q":"kim_lifts"}');
      expect(find.text('Kim'), findsOneWidget);
      expect(find.text('@kim_lifts'), findsOneWidget);
      await tap(t, find.text('Add'));
    }

    testWidgets('sent: the calls, the toast, the achievement; the search is empty again', (t) async {
      await add(t);
      expect(calls(), [
        'search_usernames',
        'GET friendships',
        'POST friendships',
        'verify_achievement_progress connector',
      ]);
      expect(FakeSupabaseInstance.calls[2].body, contains('"friend_id":"$_kim","status":"pending"'));
      expect(find.text('Buddy request sent.'), findsOneWidget);
      expect(find.text('Kim'), findsNothing);
      expect(find.text('Buddy requests'), findsOneWidget);
      await toastsGone(t);
    });

    for (final (name, row, words) in [
      ('already asked', {'status': 'pending', 'user_id': _me}, 'Request already sent — waiting on them'),
      ('they asked first', {'status': 'pending', 'user_id': _kim}, 'They already requested you — check your requests'),
      ('already buddies', {'status': 'accepted', 'user_id': _me}, "You're already buddies with Kim"),
    ]) {
      testWidgets('$name: said so, nothing sent, the result stays', (t) async {
        between = row;
        await add(t);
        expect(calls(), ['search_usernames', 'GET friendships']);
        expect(find.text(words), findsOneWidget);
        expect(find.text('Kim'), findsOneWidget);
        await toastsGone(t);
      });
    }
  });

  testWidgets('accept: the calls, the toast, the achievements; back shows the new buddy', (t) async {
    await openAdd(t);
    await tap(t, find.text('Accept'));
    expect(calls(), [
      'GET friendships',
      'PATCH friendships',
      'create_buddy_team',
      'submit_checkin',
      'GET friendships',
      for (final id in ['first_friend', 'squad_goals', 'social_butterfly', 'influencer'])
        'verify_achievement_progress $id',
    ]);
    expect(find.text('Buddy added.'), findsOneWidget);
    expect(find.text('Accept'), findsNothing);
    await toastsGone(t);
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    expect(find.text('Sam'), findsOneWidget);
    expect(find.text('A streak needs two.'), findsNothing);
  });

  testWidgets('Invite a buddy, also from the zero-buddies screen: makes a link, and says so on this page', (t) async {
    requests = [];
    await pump(t);
    await tap(t, find.text('Find by username'));
    await t.pumpAndSettle();
    FakeSupabaseInstance.calls.clear();
    final base = FakeSupabaseInstance.reply;
    final link = Completer<Object?>();
    FakeSupabaseInstance.reply = (req) => req.url.pathSegments.last == 'create_invite' ? link.future : base(req);
    await tap(t, find.text('Invite a buddy'));
    expect(calls(), ['create_invite']);
    expect(find.text('Generating invite link...').hitTestable(), findsOneWidget);
    link.complete(null); // no link: no share sheet in a test
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100)); // the first toast leaves, then this one comes
    }
    expect(find.text('Failed to generate link. Try again!').hitTestable(), findsOneWidget);
    await toastsGone(t);
  });

  testWidgets('decline: asks first; Cancel sends nothing, Decline deletes the request', (t) async {
    await openAdd(t);
    await tap(t, find.text('Decline'));
    expect(find.text('Are you sure you want to decline this buddy request?'), findsOneWidget);
    await tap(t, find.text('Cancel'));
    expect(calls(), isEmpty);
    expect(find.text('Accept'), findsOneWidget);

    await tap(t, find.text('Decline'));
    await tap(t, find.text('Decline').last);
    expect(calls(), ['DELETE friendships', 'GET friendships']);
    expect(FakeSupabaseInstance.calls.first.url.queryParameters['id'], 'eq.p-Sam');
    expect(find.text('Accept'), findsNothing);
  });

  testWidgets('remove: asks first; Cancel sends nothing, Remove removes', (t) async {
    buddy = true;
    await pump(t);
    Future<void> ask() async {
      await t.longPress(find.text('Sam'));
      await t.pumpAndSettle();
      await tap(t, find.text('Remove buddy'));
      await t.pumpAndSettle();
      expect(find.text('Are you sure you want to remove Sam?'), findsOneWidget);
    }

    await ask();
    FakeSupabaseInstance.calls.clear();
    await tap(t, find.text('Cancel'));
    await t.pumpAndSettle();
    expect(calls(), isNot(contains('remove_friend')));
    expect(find.text('Sam'), findsOneWidget);

    await ask();
    await tap(t, find.text('Remove'));
    await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 2));
    expect(calls().where((c) => c == 'remove_friend'), hasLength(1));
    expect(FakeSupabaseInstance.calls.firstWhere((c) => c.url.path.endsWith('remove_friend')).body,
        contains(_sam));
    expect(find.text('Removed Sam'), findsOneWidget);
    expect(find.text('A streak needs two.'), findsOneWidget);
    await toastsGone(t);
  });
}
