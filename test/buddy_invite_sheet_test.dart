import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/services/invite_service.dart';
import 'package:gym_buddy_app/services/tab_refresh.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/buddy_invite_sheet.dart';
import 'package:gym_buddy_app/widgets/user_avatar.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _sam = InviteAnswer(InviteSheetState.invite, inviterId: 'u1', name: 'Sam', avatarId: 'bear');
InviteAnswer _as(InviteSheetState s) =>
    InviteAnswer(s, inviterId: 'u1', name: 'Sam', avatarId: 'bear');

/// The page's server and sync, counted.
class _Fake {
  _Fake({this.preview = _sam, this.join, this.syncFails = false, this.syncGate});
  InviteAnswer preview;
  Completer<InviteAnswer>? join;
  final bool syncFails;
  final Completer<void>? syncGate;
  int previews = 0, joins = 0, syncs = 0;

  Widget page(String code, {void Function(String)? onSayHi}) => BuddyInvitePage(
        code: code,
        myAvatarId: 'lion',
        preview: (_) async {
          previews++;
          return preview;
        },
        join: (_) {
          joins++;
          return (join ??= Completer()..complete(_as(InviteSheetState.done))).future;
        },
        sync: () async {
          syncs++;
          await syncGate?.future;
          if (syncFails) throw Exception('sync down');
        },
        onSayHi: onSayHi,
      );
}

Future<void> _pump(WidgetTester t, Widget home, {bool still = true}) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
    builder: (c, child) =>
        MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: still), child: child!),
    home: home,
  ));
  await t.pump();
}

/// Stands in for Home: the post-frame check and the linkArrived listener,
/// both through one [BuddyInviteOffer].
class _Home extends StatefulWidget {
  const _Home(this.fake);
  final _Fake fake;
  @override
  State<_Home> createState() => _HomeState();
}

class _HomeState extends State<_Home> {
  final _offer = BuddyInviteOffer();

  void _check() {
    if (mounted) _offer.offer(context, widget.fake.page);
  }

  @override
  void initState() {
    super.initState();
    InviteService.linkArrived.addListener(_check);
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    InviteService.linkArrived.removeListener(_check);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const Scaffold(body: Text('home'));
}

Future<String?> _pending() => InviteService().pendingInviteCode();

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('the six states', () {
    testWidgets('1 invite', (t) async {
      await _pump(t, _Fake().page('3F9A21BC'));
      expect(find.text('Sam invited you'), findsOneWidget);
      expect(find.text('A streak needs two. Add them as your buddy and start yours.'), findsOneWidget);
      expect(find.text('Only add people you know.'), findsOneWidget);
      expect(find.text('Add buddy'), findsOneWidget);
      expect(find.text('Not now'), findsOneWidget);
    });

    testWidgets('2 adding, then 3 done; the sync runs once', (t) async {
      final f = _Fake(join: Completer());
      await _pump(t, f.page('3F9A21BC', onSayHi: (_) {}));
      await t.tap(find.text('Add buddy'));
      await t.pump();
      expect(find.text('Adding Sam…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      final greyed = t.widget<FilledButton>(find.byType(FilledButton));
      expect(greyed.onPressed, isNull);
      expect(f.syncs, 0);
      f.join!.complete(_as(InviteSheetState.done));
      await t.pump();
      await t.pump();
      expect(find.text('You and Sam are buddies'), findsOneWidget);
      expect(find.text('Your streak starts when you both check in today.'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
      expect(find.text('Say hi'), findsOneWidget);
      expect((f.joins, f.syncs), (1, 1));
    });

    testWidgets('3 done with no Say hi handler shows Done alone', (t) async {
      await _pump(t, _Fake().page('3F9A21BC'));
      await t.tap(find.text('Add buddy'));
      await t.pump();
      await t.pump();
      expect(find.text('Done'), findsOneWidget);
      expect(find.text('Say hi'), findsNothing);
    });

    testWidgets('4 already buddies', (t) async {
      await _pump(t, _Fake(preview: _as(InviteSheetState.alreadyBuddies)).page('3F9A21BC'));
      expect(find.text("You're already buddies"), findsOneWidget);
      expect(find.text('Sam is on your Buddies tab.'), findsOneWidget);
      expect(find.text('OK'), findsOneWidget);
    });

    testWidgets('5 link does not work, with no name', (t) async {
      await _pump(t, _Fake(preview: const InviteAnswer(InviteSheetState.linkDead)).page('3F9A21BC'));
      expect(find.text('This invite link no longer works'), findsOneWidget);
      expect(find.text('Ask whoever sent it for a new link.'), findsOneWidget);
      expect(find.text('OK'), findsOneWidget);
      expect(find.textContaining('Sam'), findsNothing);
      expect(find.textContaining('your buddy'), findsNothing);
    });

    testWidgets('5 a link that dies between preview and join shows no inviter', (t) async {
      final f = _Fake(join: Completer()..complete(const InviteAnswer(InviteSheetState.linkDead)));
      await _pump(t, f.page('3F9A21BC'));
      expect(find.byType(UserAvatar), findsOneWidget);
      await t.tap(find.text('Add buddy'));
      await t.pump();
      await t.pump();
      expect(find.text('This invite link no longer works'), findsOneWidget);
      expect(find.byType(UserAvatar), findsNothing);
    });

    testWidgets('6 could not add; Try again repeats the call that failed', (t) async {
      final f = _Fake(preview: const InviteAnswer(InviteSheetState.couldNotAdd));
      await _pump(t, f.page('3F9A21BC'));
      expect(find.text("Couldn't add right now"), findsOneWidget);
      expect(find.text('Check your connection and try again in a moment.'), findsOneWidget);
      expect(find.text('Not now'), findsOneWidget);
      f.preview = _sam;
      await t.tap(find.text('Try again'));
      await t.pump();
      await t.pump();
      expect(f.previews, 2);
      expect(find.text('Sam invited you'), findsOneWidget);

      // A failed join: Try again joins again, it does not preview.
      f.join = Completer()..complete(const InviteAnswer(InviteSheetState.couldNotAdd));
      await t.tap(find.text('Add buddy'));
      await t.pump();
      await t.pump();
      expect(find.text("Couldn't add right now"), findsOneWidget);
      f.join = Completer()..complete(_as(InviteSheetState.done));
      await t.tap(find.text('Try again'));
      await t.pump();
      await t.pump();
      expect((f.previews, f.joins), (2, 2));
      expect(find.text('You and Sam are buddies'), findsOneWidget);
    });
  });

  group('after done', () {
    int friendsPings() => tabRefresh[AppTab.friends]!.now.value;
    setUp(() {
      for (final r in tabRefresh.values) {
        r.stale = false;
      }
    });

    for (final fails in [false, true]) {
      testWidgets('Buddies refetches at once and after the sync (sync fails: $fails)', (t) async {
        final gate = Completer<void>();
        final f = _Fake(syncGate: gate, syncFails: fails);
        await _pump(t, f.page('3F9A21BC'));
        final before = friendsPings();
        await t.tap(find.text('Add buddy'));
        await t.pump();
        await t.pump();
        expect(find.text('You and Sam are buddies'), findsOneWidget);
        expect(friendsPings(), before + 1); // straight away, sync still out
        expect(tabRefresh[AppTab.dashboard]!.stale, isFalse);
        gate.complete();
        await t.pump();
        await t.pump();
        expect(friendsPings(), before + 2);
        expect((tabRefresh[AppTab.dashboard]!.stale, tabRefresh[AppTab.profile]!.stale), (true, true));
        expect(find.text('You and Sam are buddies'), findsOneWidget);
      });
    }
  });

  test('the 12 design doodles, and every path parses', () {
    expect(kInviteDoodles, hasLength(12));
    for (final d in kInviteDoodles) {
      for (final s in d.paths) {
        final p = parseSvgPath(s);
        expect(p.computeMetrics().isNotEmpty, isTrue, reason: s);
      }
    }
    // The arcs come out the right size: a full circle of radius 8.
    final ring = parseSvgPath(kInviteDoodles[9].paths.single).getBounds();
    expect(ring.width, closeTo(16, 0.1));
    expect(ring.height, closeTo(16, 0.1));
    expect(() => parseSvgPath('M0 0Q1 1 2 2'), throwsFormatException);
    expect(() => parseSvgPath('M0 0Z 4'), throwsFormatException);
  });

  testWidgets('a failed sync still shows done', (t) async {
    final f = _Fake(syncFails: true);
    await _pump(t, f.page('3F9A21BC'));
    await t.tap(find.text('Add buddy'));
    await t.pump();
    await t.pump();
    expect(f.syncs, 1);
    expect(find.text('You and Sam are buddies'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('the motion runs and settles to the same done state', (t) async {
    await _pump(t, _Fake().page('3F9A21BC'), still: false);
    await t.pump(const Duration(seconds: 3));
    expect(find.text('Sam invited you'), findsOneWidget);
    await t.tap(find.text('Add buddy'));
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(find.text('You and Sam are buddies'), findsOneWidget);
    await t.pumpWidget(const SizedBox()); // stops the loops
  });

  group('Home', () {
    testWidgets('Not now clears the code', (t) async {
      await InviteService().storePendingInviteCode('3F9A21BC');
      await _pump(t, _Home(_Fake()));
      await t.pumpAndSettle();
      expect(find.byType(BuddyInvitePage), findsOneWidget);
      await t.tap(find.text('Not now'));
      await t.pumpAndSettle();
      expect(find.byType(BuddyInvitePage), findsNothing);
      expect(await _pending(), isNull);
    });

    testWidgets('a second link while open opens no second page, and is offered after', (t) async {
      final f = _Fake();
      await InviteService().storePendingInviteCode('AAAA1111');
      await _pump(t, _Home(f));
      await t.pumpAndSettle();
      await InviteService.storeCodeFromLink(
          Uri.parse('https://x.supabase.co/functions/v1/invite-redirect?code=BBBB2222'));
      await t.pumpAndSettle();
      expect(find.byType(BuddyInvitePage), findsOneWidget);
      expect(f.previews, 1);

      await t.tap(find.text('Not now'));
      await t.pumpAndSettle();
      // The newer code was kept (compare-and-clear) and is offered once.
      expect(find.byType(BuddyInvitePage), findsOneWidget);
      expect(t.widget<BuddyInvitePage>(find.byType(BuddyInvitePage)).code, 'BBBB2222');
      await t.tap(find.text('Not now'));
      await t.pumpAndSettle();
      expect(find.byType(BuddyInvitePage), findsNothing);
      expect(await _pending(), isNull);
    });

    testWidgets('post-frame check and linkArrived together open one page and preview once', (t) async {
      final f = _Fake();
      await InviteService().storePendingInviteCode('3F9A21BC');
      InviteService.linkArrived.value++; // before Home: nothing listens yet
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
        builder: (c, child) =>
            MediaQuery(data: MediaQuery.of(c).copyWith(disableAnimations: true), child: child!),
        home: _Home(f),
      ));
      InviteService.linkArrived.value++; // in the same frame as the post-frame check
      await t.pumpAndSettle();
      expect(find.byType(BuddyInvitePage), findsOneWidget);
      expect(f.previews, 1);
    });
  });
}
