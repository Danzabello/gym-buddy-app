import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/home/scene_colors.dart';
import 'package:gym_buddy_app/pages/add_buddies_page.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:http/http.dart' as http;

import 'support/fake_supabase_instance.dart';
import 'support/midnight_background.dart';
import 'support/roboto.dart';

/// The look of Add buddies and its dialog (dev/buddies_mountain_spec.md). What
/// it asks of the server is in add_buddies_flows_test.dart.
const _orange = Color(0xFFEA580C);
const _long = 'Alexandra Montgomery-Featherstonehaugh Jr';

void main() {
  setUpAll(() async {
    await FakeSupabaseInstance.init('me');
    await loadRoboto(); // real widths
  });

  var requests = 1, invited = 0;
  var name = 'Sam';
  var declineWorks = true;
  var recommended = <Map<String, dynamic>>[];
  var hideWorks = true;
  setUp(() {
    recommended = [];
    hideWorks = true;
    requests = 1;
    invited = 0;
    name = 'Sam';
    declineWorks = true;
    FakeSupabaseInstance.calls.clear();
    FakeSupabaseInstance.reply = (req) {
      final q = req.url.queryParameters;
      switch (req.url.pathSegments.last) {
        case 'friendships' when req.method == 'DELETE':
          if (!declineWorks) throw Exception('offline');
          requests--;
          return null;
        case 'friendships' when req.method == 'PATCH':
          requests--;
          return null;
        case 'friendships' when req.method == 'GET':
          if (q['id'] != null) return {'user_id': 'sam', 'friend_id': 'me'};
          if (q['status'] != 'eq.pending') {
            return [
              {'status': 'pending', 'user_id': 'me'},
            ];
          }
          return [
            for (var i = 0; i < requests; i++)
              {
                'id': 'p$i',
                'user_profiles': {'display_name': name},
              },
          ];
        case 'search_usernames':
          if (req.body.contains('nobody')) return [];
          return [
            {'id': 'kim', 'display_name': name, 'username': 'kim_lifts', 'fitness_level': 'advanced'},
          ];
        case 'recommended_buddies':
          return recommended;
        case 'hide_recommended_buddy':
          if (!hideWorks) throw Exception('offline');
          return null;
        case 'create_buddy_team':
          return {'team_id': 't', 'streak_id': null};
        default:
          return [];
      }
    };
  });

  Future<void> pump(WidgetTester t,
      {Size size = const Size(376, 835),
      double text = 1,
      AccentPalette palette = AccentPalette.emeraldInk,
      Future<void> Function()? onInvite}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.fromAccent(palette),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)),
        child: child!,
      ),
      home: const Scaffold(),
    ));
    final page = AddBuddiesPage(onInvite: onInvite ?? () async => invited++);
    unawaited(t.state<NavigatorState>(find.byType(Navigator)).push(MaterialPageRoute<void>(builder: (_) => page)));
    await t.pumpAndSettle();
  }

  Future<void> search(WidgetTester t, String text) async {
    await t.enterText(find.byType(TextField), text);
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pump();
    await t.tap(f);
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
  }

  Finder button(String text) => find.ancestor(of: find.text(text), matching: find.byType(FilledButton));
  Color? fill(WidgetTester t, String text) =>
      t.widget<FilledButton>(button(text)).style!.backgroundColor!.resolve({});
  Color? ink(WidgetTester t, String text) => t.renderObject<RenderParagraph>(
      find.descendant(of: find.text(text), matching: find.byType(RichText), matchRoot: true)).text.style!.color;
  Finder card(String text) => find
      .ancestor(
          of: find.text(text),
          matching: find.byWidgetPredicate((w) =>
              w is Container && w.decoration is BoxDecoration && (w.decoration! as BoxDecoration).color == MidnightColors.card))
      .first;

  testWidgets('lies on the night picture, which the keyboard leaves alone', (t) async {
    await pump(t);
    await expectNightBehind(t);
  });

  testWidgets('the page as in the mockup', (t) async {
    await pump(t);
    expect(t.widget<AppBar>(find.byType(AppBar)).backgroundColor, Colors.transparent);
    final title = t.renderObject<RenderParagraph>(find.text('Add buddies')).text.style!;
    expect((title.fontSize, title.fontWeight, title.color), (24.0, FontWeight.w800, MidnightColors.text));
    expect(t.getSize(find.byType(BackButton)).height, greaterThanOrEqualTo(48));

    final field = t.getRect(find.byType(TextField));
    expect((field.height, field.left, field.right), (56.0, 16.0, 360.0));
    final look = t.widget<TextField>(find.byType(TextField)).decoration!;
    expect(look.fillColor, const Color(0xFF1C2840));
    expect((look.border! as OutlineInputBorder).borderRadius, BorderRadius.circular(28));
    final icon = t.getRect(find.byIcon(Icons.search));
    expect(icon.left - field.left, 20);
    expect(t.getRect(find.text('Search by username...')).left - icon.right, closeTo(12, .5));

    // The request.
    expect(find.text('Wants to be your gym buddy'), findsOneWidget);
    expect((fill(t, 'Accept'), ink(t, 'Accept')), (const Color(0xFF10B981), const Color(0xFF06281D)));
    expect((fill(t, 'Decline'), ink(t, 'Decline')), (Colors.transparent, MidnightColors.text));
    expect(t.widget<FilledButton>(button('Decline')).style!.side!.resolve({})!.color, MidnightColors.text);
    final (accept, decline) = (t.getRect(button('Accept')), t.getRect(button('Decline')));
    expect((accept.height, decline.height, accept.top), (48.0, 48.0, decline.top));
    expect(accept.width, closeTo(decline.width, .1));
    expect(accept.left - t.getRect(card('Accept')).left, 16);

    // Who is not here yet: 24 under it.
    expect(t.getRect(card('Not on Gym Buddy yet?')).top - (accept.bottom + 16), 24);
    expect(find.text('Send them a link and build a streak together'), findsOneWidget);
    final invite = t.getRect(button('Invite a buddy'));
    expect((invite.height, invite.left, invite.right), (56.0, 32.0, 344.0));
    expect(fill(t, 'Invite a buddy'), _orange);
  });

  testWidgets('the request count: an orange circle with dark text; none, no circle', (t) async {
    requests = 3;
    await pump(t);
    final count = find.byKey(const ValueKey('requestCount'));
    expect((t.widget<Container>(count).decoration! as ShapeDecoration).color, _orange);
    expect(t.getSize(count), const Size(24, 24));
    expect(ink(t, '3'), const Color(0xFF111827));
    requests = 0;
    await pump(t);
    expect(count, findsNothing);
  });

  testWidgets('no requests: a card that says so, 24 above the invite', (t) async {
    requests = 0;
    await pump(t);
    expect(find.text('No pending requests'), findsOneWidget);
    expect(find.text('Search above to add a buddy'), findsOneWidget);
    expect(t.getRect(card('Not on Gym Buddy yet?')).top - t.getRect(card('No pending requests')).bottom, 24);
  });

  testWidgets('after the last request the card says what you did', (t) async {
    await pump(t);
    await tap(t, find.text('Accept'));
    expect(find.text('Sam is your buddy now'), findsOneWidget);
    expect(find.text('No pending requests'), findsNothing);
    await t.pump(const Duration(seconds: 6));

    requests = 1;
    await pump(t);
    await tap(t, find.text('Decline'));
    await tap(t, find.text('Decline').last);
    expect(find.text('You declined the request from Sam'), findsOneWidget);
  });

  testWidgets('a decline that failed: the request stays, and nothing says it is declined', (t) async {
    declineWorks = false;
    await pump(t);
    await tap(t, find.text('Decline'));
    await tap(t, find.text('Decline').last);
    await t.pumpAndSettle();
    expect(find.text('Accept'), findsOneWidget);
    expect(find.textContaining('You declined'), findsNothing);
  });

  for (final (answer, words) in [
    ('Accept', "Couldn't accept the request. Check your internet and try again."),
    ('Decline', "Couldn't decline the request. Check your internet and try again."),
  ]) {
    testWidgets('$answer without internet: said so, asked again, and the request stays', (t) async {
      await pump(t);
      final base = FakeSupabaseInstance.reply;
      FakeSupabaseInstance.reply = (_) => throw Exception('offline');
      FakeSupabaseInstance.calls.clear();
      await tap(t, find.text(answer));
      if (answer == 'Decline') await tap(t, find.text('Decline').last);
      // A read is tried again a few times before it counts as failed.
      for (var i = 0; i < 20 && find.text(words).evaluate().isEmpty; i++) {
        expect(find.bySemanticsLabel('Answering the request'), findsOneWidget);
        await t.pump(const Duration(seconds: 1));
      }
      expect(find.text(words), findsOneWidget);
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(seconds: 1));
      }
      expect(FakeSupabaseInstance.calls.last.url.queryParameters['status'], 'eq.pending');
      expect(find.text('Accept'), findsOneWidget);
      expect(find.textContaining(RegExp('is your buddy now|You declined|No pending')), findsNothing);

      FakeSupabaseInstance.reply = base;
      await tap(t, find.text('Accept'));
      expect(find.text('Sam is your buddy now'), findsOneWidget);
      await t.pump(const Duration(seconds: 6));
    });
  }

  testWidgets('a request that was withdrawn: the failed accept takes it off the page', (t) async {
    await pump(t);
    final base = FakeSupabaseInstance.reply;
    FakeSupabaseInstance.reply =
        (req) => req.url.queryParameters['id'] != null ? http.Response('{"message":"no row"}', 406, request: req) : base(req);
    requests = 0;
    await tap(t, find.text('Accept'));
    await t.pump(const Duration(seconds: 6));
    expect(find.text('Accept'), findsNothing);
    expect(find.text('No pending requests'), findsOneWidget);
  });

  testWidgets('a search that failed says so, not "No user found"; Try again finds them', (t) async {
    name = 'Kim';
    await pump(t);
    final base = FakeSupabaseInstance.reply;
    FakeSupabaseInstance.reply = (_) => throw Exception('offline');
    await search(t, 'kim_lifts');
    expect(find.text("Couldn't search"), findsOneWidget);
    expect(find.text('Check your internet and try again.'), findsOneWidget);
    expect(find.text('No user found'), findsNothing);
    expect((fill(t, 'Try again'), ink(t, 'Try again')), (MidnightColors.text, const Color(0xFF111827)));
    expect(t.getSize(button('Try again')).height, 48);

    FakeSupabaseInstance.reply = base;
    await tap(t, find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text("Couldn't search"), findsNothing);
    expect(find.text('Kim'), findsOneWidget);
    await search(t, 'nobody');
    expect(find.text('No user found'), findsOneWidget);
  });

  for (final text in const [1.0, 3.2]) {
    testWidgets('requests that could not load say so, not "No pending requests"; Try again loads them, text x$text',
        (t) async {
      final base = FakeSupabaseInstance.reply;
      FakeSupabaseInstance.reply = (_) => throw Exception('offline');
      // A read is tried again a few times before it counts as failed.
      Future<void> wait() async {
        for (var i = 0; i < 20; i++) {
          await t.pump(const Duration(seconds: 1));
        }
      }

      await pump(t, size: const Size(360, 640), text: text);
      await wait();
      expect(find.text("Couldn't load your requests"), findsOneWidget);
      expect(find.text('Check your internet and try again.'), findsOneWidget);
      expect(find.text('No pending requests'), findsNothing);
      expect((fill(t, 'Try again'), ink(t, 'Try again')), (MidnightColors.text, const Color(0xFF111827)));
      expect(t.getSize(button('Try again')).height, greaterThanOrEqualTo(48));
      expect(t.takeException(), isNull);

      // Still offline: it waits in place, then says so again.
      await tap(t, find.text('Try again'));
      expect(find.bySemanticsLabel('Loading your buddy requests'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      expect(find.text("Couldn't load your requests"), findsOneWidget);
      await wait();
      expect(find.text('Try again'), findsOneWidget);

      FakeSupabaseInstance.reply = base;
      await tap(t, find.text('Try again'));
      await t.pumpAndSettle();
      expect(find.text("Couldn't load your requests"), findsNothing);
      await t.scrollUntilVisible(find.text('Accept'), -100, scrollable: find.byType(Scrollable).first);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('results: name, username, level and a cream Add; asked, it says Requested and is done', (t) async {
    name = 'Kim';
    await pump(t);
    await search(t, 'kim_lifts');
    for (final text in ['Kim', '@kim_lifts', 'ADVANCED']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.text('Buddy requests'), findsNothing);
    expect(find.text('Not on Gym Buddy yet?'), findsNothing);
    expect((fill(t, 'Add'), ink(t, 'Add')), (const Color(0xFFF8E7C9), const Color(0xFF111827)));
    expect(t.getSize(button('Add')), const Size(96, 48));

    await tap(t, find.text('Add')); // the server: already asked
    final style = t.widget<FilledButton>(button('Requested'));
    expect(style.onPressed, isNull);
    expect(style.style!.backgroundColor!.resolve({WidgetState.disabled}), MidnightColors.text.withAlpha(0x24));
    expect(ink(t, 'Requested'), MidnightColors.text);
    final size = t.getSize(button('Requested'));
    expect((size.height, size.width >= 96), (48.0, true));
    await t.pump(const Duration(seconds: 6));

    // Still so when they are found again.
    await search(t, '');
    await search(t, 'kim_lifts');
    expect(find.text('Requested'), findsOneWidget);
  });

  testWidgets('nobody found: said so', (t) async {
    await pump(t);
    await search(t, 'nobody');
    expect(find.text('No user found'), findsOneWidget);
    expect(find.text('Search by exact username'), findsOneWidget);
    expect(find.textContaining('exist'), findsNothing);
    await t.tap(find.byTooltip('Clear search'));
    await t.pumpAndSettle();
    expect(find.text('Buddy requests'), findsOneWidget);
  });

  group('the search waits until the typing stops', () {
    Iterable<String> asked() =>
        FakeSupabaseInstance.calls.where((c) => c.url.path.endsWith('search_usernames')).map((c) => c.body);
    Future<void> type(WidgetTester t, String text, {int wait = 0}) async {
      await t.enterText(find.byType(TextField), text);
      await t.pump(Duration(milliseconds: wait));
    }

    testWidgets('one search for the whole name, not one a letter', (t) async {
      await pump(t);
      for (final text in ['k', 'ki', 'kim']) {
        await type(t, text, wait: 300);
      }
      expect(asked(), isEmpty);
      expect(find.text('No user found'), findsNothing); // not said before it has looked
      expect(find.bySemanticsLabel('Searching'), findsOneWidget);
      await t.pump(const Duration(milliseconds: 100));
      await t.pumpAndSettle();
      expect(asked(), ['{"q":"kim"}']);
      expect(find.text('@kim_lifts'), findsOneWidget);
    });

    testWidgets('cleared or only spaces: no search', (t) async {
      await pump(t);
      await type(t, 'kim');
      await t.tap(find.byTooltip('Clear search'));
      await t.pump(const Duration(seconds: 1));
      await type(t, '   ', wait: 1000);
      expect(find.text('Buddy requests'), findsOneWidget);
      expect(asked(), isEmpty);
    });

    testWidgets('the page left before the answer: no error', (t) async {
      final base = FakeSupabaseInstance.reply;
      final late = Completer<Object?>();
      FakeSupabaseInstance.reply = (req) => req.body.contains('kim') ? late.future : base(req);
      await pump(t);
      await type(t, 'kim', wait: 400);
      expect(asked(), hasLength(1));
      await t.tap(find.byType(BackButton));
      await t.pumpAndSettle();
      expect(find.byType(AddBuddiesPage), findsNothing);
      late.complete([]);
      await t.pump(const Duration(seconds: 1));
      expect(t.takeException(), isNull);
    });

    testWidgets('a late answer to an older text is not shown', (t) async {
      final base = FakeSupabaseInstance.reply;
      final late = Completer<Object?>();
      FakeSupabaseInstance.reply = (req) => req.body.contains('kim_lifts') ? late.future : base(req);
      await pump(t);
      await type(t, 'kim_lifts');
      await t.pump(const Duration(milliseconds: 400));
      await search(t, 'nobody');
      expect(asked(), hasLength(2));
      late.complete([
        {'id': 'kim', 'display_name': 'Kim', 'username': 'kim_lifts', 'fitness_level': 'advanced'},
      ]);
      await t.pumpAndSettle();
      expect(find.text('Kim'), findsNothing);
      expect(find.text('No user found'), findsOneWidget);
    });
  });

  group('recommended', () {
    Map<String, dynamic> person(String username, [int n = 2]) =>
        {'id': 'id_$username', 'username': username, 'avatar_id': null, 'buddies_in_common': n};
    Finder x(String username) => find.byTooltip('Hide $username');
    List<String> asked(String target) =>
        [for (final c in FakeSupabaseInstance.calls) if (c.url.pathSegments.last == target) c.body];

    testWidgets('between the requests and the invite: username, how many in common, Add and an X', (t) async {
      recommended = [person('sam_lifts', 3), person('kim_runs')];
      await pump(t);
      final title = t.getRect(find.text('Recommended'));
      final (first, second) = (t.getRect(card('sam_lifts')), t.getRect(card('kim_runs')));
      // A card's box ends in the gap of 8 under it.
      expect(title.top - (t.getRect(card('Accept')).bottom - 8), 24);
      expect((first.top - title.bottom, second.top - first.bottom), (12.0, 0.0));
      expect(t.getRect(card('Not on Gym Buddy yet?')).top - (second.bottom - 8), 24);
      expect(find.text('3 buddies in common'), findsOneWidget);
      expect(find.text('2 buddies in common'), findsOneWidget);
      final (add, hide) = (t.getRect(button('Add').first), t.getRect(x('sam_lifts')));
      expect((add.height, hide.size), (48.0, const Size(48, 48)));
      expect(hide.left, greaterThanOrEqualTo(add.right));
      expect((fill(t, 'Invite a buddy'), t.widget<FilledButton>(button('Add').first).style!.backgroundColor!.resolve({})),
          (_orange, MidnightColors.text));
      // On one line each.
      expect(t.getSize(find.text('sam_lifts')).height, lessThan(30));
      expect(t.getSize(find.text('3 buddies in common')).height, 16);
    });

    for (final (why, reply) in <(String, Object? Function(http.Request))>[
      ('nobody', (_) => <dynamic>[]),
      ('a failed read', (req) => http.Response('{"message":"no"}', 400, request: req)),
      ('no internet', (_) => throw Exception('offline')),
    ]) {
      testWidgets('$why: no section, and the rest of the page is there', (t) async {
        final base = FakeSupabaseInstance.reply;
        FakeSupabaseInstance.reply =
            (req) => req.url.pathSegments.last == 'recommended_buddies' ? reply(req) : base(req);
        await pump(t);
        await t.pump(const Duration(seconds: 20));
        expect(find.text('Recommended'), findsNothing);
        expect(find.text('Accept'), findsOneWidget);
        expect(find.text('Invite a buddy'), findsOneWidget);
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('a search takes its place; cleared, it is back without asking again', (t) async {
      recommended = [person('sam_lifts')];
      await pump(t);
      await search(t, 'kim_lifts');
      expect(find.text('Recommended'), findsNothing);
      await search(t, '');
      expect(find.text('Recommended'), findsOneWidget);
      expect(asked('recommended_buddies'), hasLength(1));
    });

    testWidgets('Add sends the request and then says Requested', (t) async {
      recommended = [person('sam_lifts')];
      final base = FakeSupabaseInstance.reply;
      FakeSupabaseInstance.reply = (req) => req.method == 'GET' && req.url.queryParameters['or'] != null ? [] : base(req);
      await pump(t);
      await tap(t, find.text('Add'));
      await t.pumpAndSettle();
      final sent = FakeSupabaseInstance.calls.where((c) => c.method == 'POST' && c.url.pathSegments.last == 'friendships');
      expect(sent.single.body, contains('"friend_id":"id_sam_lifts","status":"pending"'));
      expect(find.text('Requested'), findsOneWidget);
      expect(t.widget<FilledButton>(button('Requested')).onPressed, isNull);
      await t.pump(const Duration(seconds: 6));
    });

    testWidgets('the X hides that one at once and tells the server; the last one takes the title with it', (t) async {
      recommended = [person('sam_lifts'), person('kim_runs')];
      await pump(t);
      await tap(t, x('sam_lifts'));
      expect(find.text('sam_lifts'), findsNothing);
      expect(find.text('kim_runs'), findsOneWidget);
      expect(asked('hide_recommended_buddy'), ['{"p_user_id":"id_sam_lifts"}']);
      await tap(t, x('kim_runs'));
      expect(find.text('Recommended'), findsNothing);
      expect(asked('recommended_buddies'), hasLength(1)); // nobody takes their place
    });

    testWidgets('an X that failed: back in the same place, and said so', (t) async {
      recommended = [person('sam_lifts'), person('kim_runs')];
      hideWorks = false;
      await pump(t);
      await tap(t, x('sam_lifts'));
      for (var i = 0; i < 20 && find.text('sam_lifts').evaluate().isEmpty; i++) {
        await t.pump(const Duration(seconds: 1));
      }
      expect(find.text("Couldn't hide sam_lifts. Try again later."), findsOneWidget);
      expect(t.getRect(find.text('sam_lifts')).top, lessThan(t.getRect(find.text('kim_runs')).top));
      await t.pump(const Duration(seconds: 6));
    });

    testWidgets('read out: a title, and who each button is about', (t) async {
      final sem = t.ensureSemantics();
      recommended = [person('sam_lifts')];
      await pump(t);
      expect(t.getSemantics(find.text('Recommended')), isSemantics(label: 'Recommended', isHeader: true));
      expect(find.bySemanticsLabel(RegExp('sam_lifts\n2 buddies in common')), findsOneWidget);
      expect(find.bySemanticsLabel('Add sam_lifts'), findsOneWidget);
      expect(t.getSemantics(x('sam_lifts')), isSemantics(tooltip: 'Hide sam_lifts', isButton: true));
      sem.dispose();
    });

    for (final text in const [1.0, 2.0, 3.2]) {
      testWidgets('360 x 640, text x$text, the longest username: nothing overflows, every button is 48', (t) async {
        recommended = [person('wwwwwwwwwwwwwwwwwwww', 12)];
        await pump(t, size: const Size(360, 640), text: text);
        await t.scrollUntilVisible(x('wwwwwwwwwwwwwwwwwwww'), 100, scrollable: find.byType(Scrollable).first);
        await t.ensureVisible(find.text('Add'));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(t.getSize(button('Add')).height, greaterThanOrEqualTo(48));
        expect(t.getSize(x('wwwwwwwwwwwwwwwwwwww')), const Size(48, 48));
        await tap(t, find.text('Add'));
        expect(t.takeException(), isNull);
        expect(find.text('Requested'), findsOneWidget);
        await t.pump(const Duration(seconds: 6));
      });
    }
  });

  testWidgets('Invite a buddy shares once, however often it is tapped', (t) async {
    final sharing = Completer<void>();
    await pump(t, onInvite: () {
      invited++;
      return sharing.future;
    });
    await tap(t, find.text('Invite a buddy'));
    await tap(t, find.text('Invite a buddy'));
    expect(invited, 1);
    sharing.complete();
    await t.pump();
    await tap(t, find.text('Invite a buddy'));
    expect(invited, 2);
  });

  testWidgets('read out: who each button is about, the count, what is found', (t) async {
    final sem = t.ensureSemantics();
    await pump(t);
    for (final label in ['Accept the request from Sam', 'Decline the request from Sam']) {
      expect(t.getSemantics(find.bySemanticsLabel(label)), matchesSemantics(
        label: label, isButton: true, hasEnabledState: true, isEnabled: true, isFocusable: true,
        hasTapAction: true, hasFocusAction: true), reason: label);
    }
    expect(find.bySemanticsLabel('Buddy requests, 1 waiting'), findsOneWidget);
    expect(find.bySemanticsLabel('Sam\nWants to be your gym buddy'), findsOneWidget);
    await search(t, 'kim_lifts');
    expect(find.bySemanticsLabel('Add Sam'), findsOneWidget);
    await tap(t, find.text('Add'));
    expect(find.bySemanticsLabel('Request sent to Sam'), findsOneWidget);
    await t.pump(const Duration(seconds: 6));
    sem.dispose();
  });

  testWidgets('Signal Blue, a light skin: the page and the dialog are the same midnight', (t) async {
    await pump(t, palette: AccentPalette.signalBlue);
    // Every word is light on midnight, or dark on a light button.
    void check(Set<String> dark) {
      for (final p in t.renderObjectList<RenderParagraph>(find.byType(RichText))) {
        final text = p.text.toPlainText();
        if (!text.contains(RegExp('[A-Za-z]'))) continue; // icons, avatars, the count
        final light = p.text.style!.color!.computeLuminance() > .3;
        expect(light, !dark.contains(text), reason: text);
      }
    }

    check({'Accept', 'Invite a buddy'});
    expect(fill(t, 'Invite a buddy'), _orange);
    await tap(t, find.text('Decline'));
    expect(t.widget<AlertDialog>(find.byType(AlertDialog)).backgroundColor, MidnightColors.card);
    final question = t.renderObject<RenderParagraph>(find.textContaining('Are you sure'));
    expect(question.text.style!.color, MidnightColors.muted);
    expect(ink(t, 'Decline request'), MidnightColors.text);
    expect(ink(t, 'Cancel'), MidnightColors.text);
  });

  testWidgets('the dialog: Cancel and the answer are 48 high', (t) async {
    await pump(t);
    await tap(t, find.text('Decline'));
    expect(t.getSize(button('Cancel')).height, 48);
    expect(t.getSize(button('Decline').last).height, 48);
    expect(t.widget<FilledButton>(button('Decline').last).style!.backgroundColor!.resolve({}), const Color(0xFFF87171));
  });

  for (final text in const [1.0, 2.0, 3.2]) {
    testWidgets('360 x 640, text x$text, a long name: nothing overflows, every button is 48 high', (t) async {
      name = _long;
      requests = 2;
      await pump(t, size: const Size(360, 640), text: text);
      Future<void> check(String where) async {
        expect(t.takeException(), isNull, reason: where);
        for (final e in find.byType(FilledButton).evaluate()) {
          expect(e.size!.height, greaterThanOrEqualTo(48), reason: where);
        }
      }

      await check('requests');
      await t.scrollUntilVisible(find.text('Invite a buddy'), 200, scrollable: find.byType(Scrollable).first);
      await check('invite');
      await t.scrollUntilVisible(find.text('Decline').first, -200, scrollable: find.byType(Scrollable).first);
      await tap(t, find.text('Decline').first);
      await check('dialog');
      await tap(t, find.text('Cancel'));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.byType(TextField), -200, scrollable: find.byType(Scrollable).first);
      await search(t, 'kim_lifts');
      await check('results');
      await tap(t, find.text('Add'));
      await check('requested');
      await t.pump(const Duration(seconds: 6));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.byType(TextField), -200, scrollable: find.byType(Scrollable).first);
      await search(t, 'nobody');
      await check('nobody');
    });
  }
}
