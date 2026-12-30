import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/home/buddies_chats.dart';
import 'package:gym_buddy_app/home/buddies_layout.dart';
import 'package:gym_buddy_app/home/buddies_search.dart';
import 'package:gym_buddy_app/home/buddies_states.dart';
import 'package:gym_buddy_app/home/buddy_scene.dart';
import 'package:gym_buddy_app/home/buddy_scene_logic.dart';
import 'package:gym_buddy_app/home/scene_colors.dart';
import 'package:gym_buddy_app/services/chat_service.dart' show ChatService;
import 'package:gym_buddy_app/services/tab_refresh.dart';
import 'package:gym_buddy_app/theme/accent_theme_provider.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/buddy_chat_row.dart';
import 'package:gym_buddy_app/widgets/buddy_options_sheet.dart';
import 'package:gym_buddy_app/widgets/friends_page_modern.dart';
import 'package:gym_buddy_app/widgets/profile_view_dialog.dart';
import 'package:gym_buddy_app/widgets/skeleton_box.dart';
import 'package:gym_buddy_app/widgets/zero_buddies_view.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_supabase_instance.dart';
import 'support/roboto.dart';

const _me = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const _sam = 'bbbbbbbb-0001-4aaa-8aaa-aaaaaaaaaaaa';
const _long = 'Alexandra Montgomery-Featherstonehaugh Jr';

final _surface = find.byKey(const ValueKey('panelSurface'));

void main() {
  setUpAll(() async {
    await FakeSupabaseInstance.init(_me);
    await loadRoboto();
  });
  tearDown(() => shownTab.value = null);

  /// What the server answers for the buddies: a list, an error or a wait.
  Object? Function() friendships = () => [];
  var requests = 0;
  setUp(() {
    SharedPreferences.setMockInitialValues({}); // no saved buddies
    ChatService.session = null;
    friendships = () => [];
    requests = 0;
    FakeSupabaseInstance.calls.clear();
    FakeSupabaseInstance.reply = (req) => switch (req.url.pathSegments.last) {
          'friendships' when req.url.queryParameters['status'] == 'eq.accepted' => friendships(),
          'friendships' => [
              for (var i = 0; i < requests; i++) {'id': 'p$i', 'user_profiles': {'display_name': 'Kim'}},
            ],
          'user_profiles' => [
              {'id': _sam, 'display_name': 'Sam'},
            ],
          _ => [],
        };
  });
  List<Object> sam() => [
        {'id': 'f1', 'user_id': _me, 'friend_id': _sam, 'status': 'accepted'},
      ];
  http.Response error() => http.Response('{"code":"500","message":"no"}', 500,
      headers: {'content-type': 'application/json; charset=utf-8'},
      request: http.Request('GET', Uri.parse('https://example.supabase.co')));

  Future<void> pump(WidgetTester t,
      {Size size = const Size(376, 835),
      double text = 1,
      bool still = false,
      AccentPalette palette = AccentPalette.emeraldInk,
      Widget page = const FriendsPageModern()}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ChangeNotifierProvider(
      create: (_) => AccentThemeProvider(),
      child: MaterialApp(
        theme: AppTheme.fromAccent(palette),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(text), disableAnimations: still),
          child: child!,
        ),
        home: page,
      ),
    ));
  }

  BuddyScene scene(WidgetTester t) => t.widget<BuddyScene>(find.byType(BuddyScene));

  group('loading', () {
    testWidgets('the shape of the tab: the tabs and the rows where they will be', (t) async {
      final reply = Completer<Object?>();
      friendships = () => reply.future;
      await pump(t);
      await t.pump(const Duration(milliseconds: 100));
      expect(find.byType(BuddiesSkeleton), findsOneWidget);
      expect(find.byType(BuddiesHeadlineSkeleton), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(ZeroBuddiesView), findsNothing);
      expect(scene(t).buddies, isEmpty);
      expect(find.bySemanticsLabel('Loading your buddies.'), findsOneWidget);

      final panel = t.getRect(_surface);
      Finder box(Color colour) => find.descendant(
          of: find.byType(BuddiesSkeleton),
          matching: find.byWidgetPredicate(
              (w) => w is DecoratedBox && (w.decoration as BoxDecoration).color == colour));
      final track = t.getRect(box(MidnightColors.track));
      final rows = [for (final e in box(MidnightColors.row).evaluate()) t.getRect(find.byElementPredicate((x) => x == e))];
      reply.complete(sam());
      await t.pumpAndSettle();

      expect(find.byType(BuddiesSkeleton), findsNothing);
      expect(t.getRect(_surface), panel);
      final tabs = t.getRect(find.ancestor(of: find.byType(TabBar), matching: find.byType(DecoratedBox)).first);
      expect(track, tabs);
      final row = t.getRect(find.descendant(of: find.byType(BuddyChatRow), matching: find.byType(DecoratedBox)).first);
      expect(rows.first, row);
      expect(rows[1].top - rows[0].bottom, 8);
    });

    testWidgets('reduced motion: nothing shimmers', (t) async {
      final reply = Completer<Object?>();
      friendships = () => reply.future;
      await pump(t, still: true);
      await t.pump();
      expect(find.byType(SkeletonBox), findsWidgets);
      expect(find.descendant(of: find.byType(SkeletonBox), matching: find.byType(ShaderMask)), findsNothing);
      reply.complete([]);
      await t.pumpAndSettle();
    });

    testWidgets('back from Add buddies with nobody: no loading in between', (t) async {
      await pump(t);
      await t.pumpAndSettle();
      await t.tap(find.byIcon(Icons.person_add_outlined));
      await t.pumpAndSettle();
      final reply = Completer<Object?>();
      friendships = () => reply.future;
      await t.tap(find.byType(BackButton));
      await t.pump();
      await t.pump(const Duration(milliseconds: 500));
      expect(find.byType(ZeroBuddiesView), findsOneWidget);
      expect(scene(t).stage, BuddyStage.none);
      reply.complete(sam());
      await t.pumpAndSettle();
      expect(find.byType(BuddyChatRow), findsOneWidget);
    });
  });

  group('the first load failed', () {
    testWidgets('says so, not "a streak needs two"; Try again brings the buddies', (t) async {
      friendships = error;
      await pump(t);
      await t.pumpAndSettle();
      expect(find.text("Couldn't load your buddies"), findsOneWidget);
      expect(find.text('Check your internet and try again.'), findsOneWidget);
      expect(find.byType(ZeroBuddiesView), findsNothing);
      expect(find.byType(BuddiesHeadline), findsNothing);
      expect(scene(t).buddies, isEmpty, reason: 'no tent of mine, and no empty one');
      expect(find.bySemanticsLabel(RegExp('tent|Loading')), findsNothing);
      final button = find.widgetWithText(FilledButton, 'Try again');
      expect(t.getSize(button).height, 56);
      expect(t.widget<FilledButton>(button).style!.backgroundColor!.resolve({}), MidnightColors.text);

      final reply = Completer<Object?>();
      friendships = () => reply.future;
      await t.tap(button);
      await t.pump();
      expect(find.byType(BuddiesSkeleton), findsOneWidget);
      reply.complete(sam());
      await t.pumpAndSettle();
      expect(find.byType(BuddyChatRow), findsOneWidget);
    });

    testWidgets('a pull down tries again too; nobody there is then said', (t) async {
      friendships = error;
      await pump(t);
      await t.pumpAndSettle();
      friendships = () => [];
      await t.fling(find.byType(BuddiesLoadFailed), const Offset(0, 300), 1000);
      await t.pumpAndSettle();
      expect(find.byType(BuddiesLoadFailed), findsNothing);
      expect(find.byType(ZeroBuddiesView), findsOneWidget);
    });

    testWidgets('with buddies saved from earlier today: those, not the error', (t) async {
      friendships = sam;
      await pump(t);
      await t.pumpAndSettle();
      friendships = error;
      await pump(t, page: FriendsPageModern(key: UniqueKey()));
      await t.pumpAndSettle();
      expect(find.byType(BuddyChatRow), findsOneWidget);
      expect(find.byType(BuddiesLoadFailed), findsNothing);
    });

    for (final (who, answer, view) in [
      ('a buddy', sam, BuddiesChats),
      ('nobody', () => <Object>[], ZeroBuddiesView),
    ]) {
      testWidgets('a later load that fails keeps what is shown: $who', (t) async {
        friendships = answer;
        await pump(t);
        await t.pumpAndSettle();
        friendships = error;
        await t.fling(_surface, const Offset(0, 300), 1000);
        await t.pumpAndSettle();
        expect(find.byType(view), findsOneWidget);
        expect(find.byType(BuddiesLoadFailed), findsNothing);
      });
    }
  });

  testWidgets('nobody yet, one request waiting: accept it, and back there is a buddy', (t) async {
    requests = 1;
    await pump(t);
    await t.pumpAndSettle();
    expect(scene(t).stage, BuddyStage.none);
    expect(scene(t).buddies.single.lit, isNotNull);
    final row = find.text('1 buddy request waiting');
    await t.ensureVisible(row);
    await t.pump();
    await t.tap(row);
    await t.pumpAndSettle();
    final base = FakeSupabaseInstance.reply;
    FakeSupabaseInstance.reply = (req) => switch (req.url.pathSegments.last) {
          'friendships' when req.url.queryParameters['id'] != null && req.method == 'GET' =>
            {'user_id': _sam, 'friend_id': _me},
          'create_buddy_team' => {'team_id': 't', 'streak_id': null},
          _ => base(req),
        };
    friendships = sam;
    requests = 0;
    await t.tap(find.text('Accept'));
    await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 20));
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    expect(find.byType(ZeroBuddiesView), findsNothing);
    expect(find.byType(BuddyChatRow), findsOneWidget);
  });

  group('hold a chat row', () {
    var did = <String>[];
    setUp(() => did = []);

    Future<void> open(WidgetTester t,
        {int? streak = 14, String name = 'Sam', Size size = const Size(376, 835), double text = 1,
        bool still = false, AccentPalette palette = AccentPalette.emeraldInk}) async {
      await pump(t, size: size, text: text, still: still, palette: palette,
          page: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showBuddyOptions(
                  context,
                  name: name,
                  avatar: const SizedBox.square(dimension: 48),
                  streak: streak,
                  onMessage: () => did.add('message'),
                  onInvite: () => did.add('invite'),
                  onProfile: () => did.add('profile'),
                  onRemove: () => did.add('remove'),
                ),
                child: const Text('open'),
              ),
            ),
          ));
      await t.tap(find.text('open'));
      await t.pump();
    }

    const actions = {
      'Message': 'message',
      'Invite to workout': 'invite',
      'View profile': 'profile',
      'Remove buddy': 'remove',
    };

    testWidgets('as in the mockup: name and streak, then the four, 56 high or more', (t) async {
      final sem = t.ensureSemantics();
      await open(t, palette: AccentPalette.signalBlue); // midnight on a light skin too
      await t.pumpAndSettle();
      final sheet = t.widget<BottomSheet>(find.byType(BottomSheet));
      expect(sheet.backgroundColor, const Color(0xFF111A2B));
      expect((sheet.shape! as RoundedRectangleBorder).borderRadius,
          const BorderRadius.vertical(top: Radius.circular(28)));
      expect(t.widget<ModalBarrier>(find.byType(ModalBarrier).last).color, const Color(0x9E000000));
      final top = t.getTopLeft(find.byType(BottomSheet));
      final handle = find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byWidgetPredicate((w) => w is DecoratedBox && (w.decoration as BoxDecoration).color == MidnightColors.muted));
      expect(t.getSize(handle), const Size(40, 4));
      expect(t.getTopLeft(handle).dy - top.dy, 12);

      expect(find.bySemanticsLabel('Sam\n14 day streak'), findsOneWidget);
      var y = t.getTopLeft(find.text('14 day streak')).dy;
      for (final title in actions.keys) {
        expect(t.getTopLeft(find.text(title)).dy, greaterThan(y), reason: title);
        y = t.getTopLeft(find.text(title)).dy;
        expect(t.getSize(find.ancestor(of: find.text(title), matching: find.byType(InkWell))).height,
            greaterThanOrEqualTo(56));
        expect(find.bySemanticsLabel(RegExp('^$title\\. ')), findsOneWidget);
        expect(t.widget<Text>(find.text(title)).style!.color,
            title == 'Remove buddy' ? const Color(0xFFF87171) : MidnightColors.text);
      }
      for (final icon in t.widgetList<Icon>(find.descendant(of: find.byType(BottomSheet), matching: find.byType(Icon)))) {
        expect(icon.color, isNot(nightColors.streakOrange));
      }
      sem.dispose();
    });

    for (final MapEntry(key: title, value: what) in actions.entries) {
      testWidgets('$title closes the sheet and acts once, also on two quick taps', (t) async {
        await open(t);
        await t.pumpAndSettle();
        final row = t.widget<InkWell>(find.ancestor(of: find.text(title), matching: find.byType(InkWell)));
        row.onTap!();
        row.onTap!();
        await t.pumpAndSettle();
        expect(did, [what]);
        expect(find.byType(BottomSheet), findsNothing);
        expect(find.text('open'), findsOneWidget);
      });
    }

    testWidgets('a streak that is not known: only the name', (t) async {
      await open(t, streak: null);
      await t.pumpAndSettle();
      expect(find.text('Sam'), findsOneWidget);
      expect(find.textContaining('streak'), findsOneWidget, reason: 'only "Deletes your shared streak"');
    });

    testWidgets('reduced motion: it is up at once', (t) async {
      await open(t, still: true);
      await t.pump();
      final y = t.getTopLeft(find.byType(BottomSheet)).dy;
      await t.pumpAndSettle();
      expect(t.getTopLeft(find.byType(BottomSheet)).dy, y);
      expect(t.getRect(find.byType(BottomSheet)).bottom, 835);
    });

    testWidgets('on the page: the streak of the row, and View profile opens the profile', (t) async {
      friendships = sam;
      final base = FakeSupabaseInstance.reply;
      FakeSupabaseInstance.reply = (req) => req.url.pathSegments.last == 'get_user_streaks'
          ? [
              {
                'team_id': 't1', 'streak_id': 's1', 'team_name': 'T', 'team_emoji': 'x',
                'current_streak': 14, 'best_streak': 14, 'is_coach_max_team': false,
                'members': [
                  {'user_id': _me, 'display_name': 'Me'},
                  {'user_id': _sam, 'display_name': 'Sam'},
                ],
                'today_check_ins': [],
              },
            ]
          : base(req);
      await pump(t);
      await t.pumpAndSettle();
      await t.longPress(find.text('Sam'));
      await t.pumpAndSettle();
      expect(find.text('14 day streak'), findsOneWidget);
      await t.tap(find.text('View profile'));
      await t.pumpAndSettle();
      expect(find.byType(ProfileViewDialog), findsOneWidget);
    });

    for (final text in const [1.0, 2.0, 3.2]) {
      testWidgets('360 x 640, text x$text, a long name: it fits or scrolls, and so does the dialog', (t) async {
        await open(t, size: const Size(360, 640), text: text, name: _long);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        await t.ensureVisible(find.text('Remove buddy'));
        await t.pumpAndSettle();
        expect(t.getRect(find.text('Remove buddy')).bottom, lessThanOrEqualTo(640));
        await t.tap(find.text('Remove buddy'));
        await t.pumpAndSettle();
        expect(did, ['remove']);
        unawaited(confirmRemoveBuddy(t.element(find.text('open')), _long));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        for (final button in ['Cancel', 'Remove']) {
          expect(t.getSize(find.widgetWithText(FilledButton, button)).height, greaterThanOrEqualTo(48));
          expect(t.getRect(find.widgetWithText(FilledButton, button)).bottom, lessThanOrEqualTo(640));
        }
      });
    }
  });

  for (final size in const [Size(360, 640), Size(376, 835), Size(835, 376)]) {
    for (final text in const [1.0, 3.2]) {
      testWidgets('loading and failed on ${size.width.toInt()} x ${size.height.toInt()}, text x$text', (t) async {
        final palette = text == 1 ? AccentPalette.emeraldInk : AccentPalette.signalBlue;
        for (final failed in [false, true]) {
          await pump(t, size: size, text: text, palette: palette,
              page: BuddiesLayout(
                key: ValueKey(failed),
                header: const SizedBox(height: 104),
                search: BuddiesSearch(),
                row: (_, _, _) => const SizedBox.shrink(),
                trailing: (_) => const [],
                emptyPanel: (_) => failed ? BuddiesLoadFailed(onRetry: () {}) : const BuddiesSkeleton(),
                onRefresh: () async {},
                loading: !failed,
                failed: failed,
                friends: const [],
                inToday: const {},
                onBreak: const {},
                streaks: const {},
                unread: const {},
                newest: const {},
                ringColors: const {},
                myId: _me,
              ));
          await t.pump(const Duration(milliseconds: 100));
          expect(t.takeException(), isNull, reason: 'failed: $failed');
        }
        await t.scrollUntilVisible(find.text('Try again'), 50,
            scrollable: find.descendant(of: find.byType(BuddiesLoadFailed), matching: find.byType(Scrollable)));
        expect(t.widget<Text>(find.text("Couldn't load your buddies")).style!.color, MidnightColors.text);
        expect(t.takeException(), isNull);
      });
    }
  }
}
