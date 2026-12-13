import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/pages/chat_thread_page.dart';
import 'package:gym_buddy_app/services/chat_service.dart';
import 'package:gym_buddy_app/services/tab_refresh.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/buddy_chat_row.dart' show pairRingLabel;
import 'package:gym_buddy_app/widgets/pair_ring.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _me = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const _sam = 'bbbbbbbb-0001-4aaa-8aaa-aaaaaaaaaaaa';

/// The screen's view of a thread; records what the screen asks of it.
class _FakeThread extends ChangeNotifier implements ChatThread {
  _FakeThread({this.status = ChatThreadStatus.open});

  @override
  ChatThreadStatus status;
  @override
  List<ChatMessage> messages = [];
  @override
  String? conversationId = 'f1';
  @override
  DateTime? buddyLastReadAt;
  @override
  DateTime? rateLimitedUntil;
  @override
  final String buddyId = _sam;

  final sent = <String>[], retried = <String>[];
  int closes = 0, pauses = 0, resumes = 0, reloads = 0;

  @override
  bool seen(ChatMessage m) =>
      m.senderId != buddyId &&
      m.delivery == ChatDelivery.sent &&
      buddyLastReadAt != null &&
      !m.createdAt.isAfter(buddyLastReadAt!);
  @override
  ChatSendCheck send(String text) {
    sent.add(text);
    return ChatSendCheck.ok;
  }

  @override
  bool retry(String messageId) {
    retried.add(messageId);
    return true;
  }

  @override
  DateTime serverNow() => _now;
  @override
  Future<void> reload() async => reloads++;
  @override
  void close() => closes++;
  @override
  void pause() => pauses++;
  @override
  void resume() => resumes++;

  void changed() => notifyListeners();
}

final _now = DateTime(2026, 12, 9, 14, 30);

ChatMessage _msg(
  String id,
  DateTime at, {
  bool mine = false,
  ChatDelivery delivery = ChatDelivery.sent,
  String? body,
}) => ChatMessage(
  id: id,
  senderId: mine ? _me : _sam,
  recipientId: mine ? _sam : _me,
  body: body ?? 'msg $id',
  createdAt: at,
  deletesAt: at.add(chatLifetime),
  delivery: delivery,
);

DateTime _at(int h, int m, {bool yesterday = false}) => DateTime(2026, 12, yesterday ? 8 : 9, h, m);

final _c = AppColors.fromAccent(AccentPalette.emeraldInk);

Future<_FakeThread> _pump(
  WidgetTester t, {
  List<ChatMessage> messages = const [],
  ChatThreadStatus status = ChatThreadStatus.open,
  String? userId,
  double scale = 1,
  String name = 'Sam',
}) async {
  final th = _FakeThread(status: status)..messages = [...messages];
  await t.pumpWidget(
    MaterialApp(
      theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true, textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: ChatThreadPage(
        thread: th,
        buddy: {'id': _sam, 'display_name': name},
        avatar: const SizedBox.square(dimension: 36),
        streak: 14,
        meIn: false,
        buddyIn: true,
        meColor: _c.avatarRing,
        buddyColor: _c.avatarRing,
        userId: userId,
        now: () => _now,
      ),
    ),
  );
  // The loading spinner never settles.
  status == ChatThreadStatus.loading ? await t.pump() : await t.pumpAndSettle();
  return th;
}

/// Top to bottom on screen. The thread is a reversed list, so finders return
/// its rows newest first; sort by position instead.
List<String?> _texts(WidgetTester t) {
  final found = find.byType(Text).evaluate().toList()
    ..sort(
      (a, b) => t
          .getTopLeft(find.byElementPredicate((e) => e == a))
          .dy
          .compareTo(t.getTopLeft(find.byElementPredicate((e) => e == b)).dy),
    );
  return [for (final e in found) (e.widget as Text).data];
}

Color? _sendColor(WidgetTester t) => t.widget<Material>(find.byKey(const ValueKey('chatSend'))).color;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    profileZone = null;
  });

  group('helpers', () {
    test('groups by sender with a new group after 15 minutes, Yesterday then Today', () {
      final e = chatEntries(
        [
          _msg('y', _at(22, 0, yesterday: true), mine: true),
          _msg('a', _at(14, 0)),
          _msg('b', _at(14, 15)), // 15 min: same group
          _msg('c', _at(14, 31)), // 16 min: new group
          _msg('d', _at(14, 32), mine: true),
        ],
        buddyId: _sam,
        now: DateTime(2026, 12, 9, 14, 40),
      );
      String show(ChatEntry x) => switch (x) {
        ChatDayLabel(:final text) => text,
        ChatBubbleEntry(:final message) => message.id,
        ChatGroupTime(:final last) => 'time ${last.id}',
      };
      expect(e.map(show), ['Yesterday', 'y', 'time y', 'Today', 'a', 'b', 'time b', 'c', 'time c', 'd', 'time d']);
    });

    test('expired messages are left out (D33)', () {
      final e = chatEntries(
        [_msg('old', _at(14, 0, yesterday: true)), _msg('new', _at(14, 0))],
        buddyId: _sam,
        now: _now,
      );
      expect(e.whereType<ChatBubbleEntry>().map((b) => b.message.id), ['new']);
    });

    test('counter from 450, "too many" past 500, never cut', () {
      expect(chatCounterText('a' * 449), isNull);
      expect(chatCounterText('a' * 450), '50 left');
      expect(chatCounterText('a' * 500), '0 left');
      expect(chatCounterText('a' * 512), '12 too many');
    });
  });

  testWidgets('time under each group, day labels', (t) async {
    await _pump(
      t,
      messages: [
        _msg('y', _at(22, 10, yesterday: true)),
        _msg('a', _at(14, 0)),
        _msg('b', _at(14, 5)),
        _msg('c', _at(14, 25), mine: true),
      ],
    );
    final texts = _texts(t);
    expect(texts.where((x) => x == 'Yesterday' || x == 'Today'), ['Yesterday', 'Today']);
    expect(texts, containsAll(['22:10', '14:05', '14:25']));
    expect(texts, isNot(contains('14:00')), reason: 'one time per group, its last message');
  });

  testWidgets('ticks: one grey for sent, two emerald for seen', (t) async {
    final th = await _pump(
      t,
      messages: [_msg('a', _at(13, 0), mine: true), _msg('x', _at(13, 30)), _msg('b', _at(14, 0), mine: true)],
    );
    th.buddyLastReadAt = _at(13, 10);
    th.changed();
    await t.pump();
    final ticks = t.widgetList<ChatTicks>(find.byType(ChatTicks)).toList().reversed; // oldest first
    expect(ticks.map((x) => x.seen), [true, false]);
    final icons = t
        .widgetList<Icon>(find.descendant(of: find.byType(ChatTicks), matching: find.byType(Icon)))
        .toList()
        .reversed;
    expect(
      [for (final i in icons) (i.icon, i.color)],
      [(Icons.done_all, _c.successGreen), (Icons.done, _c.subtleText)],
    );
  });

  testWidgets('sending is faded with a clock; failed retries; a final failure does not', (t) async {
    final never = _msg('n', _at(14, 2), mine: true, delivery: ChatDelivery.failed)..retryable = false;
    final th = await _pump(
      t,
      messages: [
        _msg('s', _at(14, 0), mine: true, delivery: ChatDelivery.sending, body: 'going'),
        _msg('f', _at(14, 1), mine: true, delivery: ChatDelivery.failed, body: 'lost'),
        never,
      ],
    );
    final fade = find.ancestor(of: find.text('going'), matching: find.byType(Opacity));
    expect(t.widget<Opacity>(fade.first).opacity, lessThan(1));
    expect(find.byIcon(Icons.schedule), findsNWidgets(2), reason: 'the pill and the sending clock');

    expect(find.text('Not sent · Tap to retry'), findsOneWidget);
    expect(find.text('Not sent'), findsOneWidget);
    await t.tap(find.text('Not sent · Tap to retry'));
    await t.tap(find.text('Not sent'));
    expect(th.retried, ['f']);
  });

  testWidgets('450 counter, 500 limit, Send grey when empty, over, or rate limited', (t) async {
    final th = await _pump(t);
    expect(_sendColor(t), _c.sectionBackground);
    expect(find.byKey(const ValueKey('chatCounter')), findsNothing);

    await t.enterText(find.byType(TextField), 'a' * 449);
    await t.pump();
    expect(find.byKey(const ValueKey('chatCounter')), findsNothing);
    expect(_sendColor(t), _c.actionDeep);

    await t.enterText(find.byType(TextField), 'a' * 450);
    await t.pump();
    expect(find.text('50 left'), findsOneWidget);

    await t.enterText(find.byType(TextField), 'a' * 503);
    await t.pump();
    expect(find.text('3 too many'), findsOneWidget);
    expect(_sendColor(t), _c.sectionBackground);
    await t.tap(find.byKey(const ValueKey('chatSend')));
    expect(th.sent, isEmpty);
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text.length, 503, reason: 'never cut');

    await t.enterText(find.byType(TextField), 'hi\nthere');
    th.rateLimitedUntil = _now.add(const Duration(seconds: 20));
    th.changed();
    await t.pump();
    expect(_sendColor(t), _c.sectionBackground);
    expect(find.text("You're sending fast. Try again in a moment."), findsOneWidget);

    th.rateLimitedUntil = null;
    th.changed();
    await t.pump();
    await t.tap(find.byKey(const ValueKey('chatSend')));
    await t.pump();
    expect(th.sent, ['hi\nthere'], reason: 'Enter made a new line; the button sent it');
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, '');
  });

  testWidgets('the hour cap says when it resets', (t) async {
    final th = await _pump(t);
    th.rateLimitedUntil = _now.add(const Duration(minutes: 20));
    th.changed();
    await t.pump();
    expect(find.text("You've hit the hourly limit. You can send again at 14:50."), findsOneWidget);
  });

  testWidgets('ended: the box says so, messages stay, the ring is dotted', (t) async {
    final th = await _pump(t, messages: [_msg('a', _at(14, 0), body: 'still here')]);
    th.status = ChatThreadStatus.ended;
    th.changed();
    await t.pump();
    expect(find.text("You're no longer buddies"), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('still here'), findsOneWidget);
    expect(t.widget<PairRing>(find.byType(PairRing)).ended, isTrue);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('loading, load failed with Try again, empty thread', (t) async {
    await _pump(t, status: ChatThreadStatus.loading);
    expect(find.bySemanticsLabel('Loading messages'), findsOneWidget);

    Future<void> cannotSend(_FakeThread th) async {
      await t.enterText(find.byType(TextField), 'hello');
      await t.pump();
      expect(_sendColor(t), _c.sectionBackground);
      await t.tap(find.byKey(const ValueKey('chatSend')));
      expect(th.sent, isEmpty);
    }

    await cannotSend(await _pump(t, status: ChatThreadStatus.loading));

    final th = await _pump(t, status: ChatThreadStatus.loadFailed);
    expect(find.text("Couldn't load your messages."), findsOneWidget);
    await t.tap(find.text('Try again'));
    expect(th.reloads, 1);
    await cannotSend(th);

    await _pump(t, status: ChatThreadStatus.ended);
    expect(find.textContaining('Say hi'), findsNothing, reason: 'not above "no longer buddies"');

    await _pump(t);
    expect(find.text('No messages yet. Say hi to Sam.'), findsOneWidget);
    expect(find.text('Messages disappear after 24 hours'), findsOneWidget);
  });

  testWidgets('the tip card shows once per user', (t) async {
    await _pump(t, userId: 'u1');
    expect(find.byKey(const ValueKey('chatTip')), findsOneWidget);
    await t.tap(find.text('Got it'));
    await t.pump();
    expect(find.byKey(const ValueKey('chatTip')), findsNothing);

    await t.pumpWidget(const SizedBox());
    await _pump(t, userId: 'u1');
    expect(find.byKey(const ValueKey('chatTip')), findsNothing);
    await t.pumpWidget(const SizedBox());
    await _pump(t, userId: 'u2');
    expect(find.byKey(const ValueKey('chatTip')), findsOneWidget, reason: 'another user on this phone');
  });

  testWidgets('the tip is remembered only once shown, and sits above the messages', (t) async {
    final th = await _pump(t, userId: 'u4', status: ChatThreadStatus.loading);
    await t.pump();
    expect(find.byKey(const ValueKey('chatTip')), findsNothing);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('chat_tip_seen_u4'), isNull, reason: 'not seen while loading');

    th.status = ChatThreadStatus.open;
    th.messages = [for (var i = 0; i < 30; i++) _msg('m$i', _at(13, i), body: 'line $i')];
    th.changed();
    await t.pumpAndSettle();
    final tip = find.byKey(const ValueKey('chatTip'));
    expect(tip.hitTestable(), findsOneWidget, reason: 'pinned, not scrolled away');
    expect(t.getTopLeft(tip).dy, lessThan(t.getTopLeft(find.text('line 29')).dy));
    expect(prefs.getBool('chat_tip_seen_u4'), isTrue);
  });

  testWidgets('long-press shows when it was sent and when it goes (D34)', (t) async {
    await _pump(
      t,
      messages: [
        _msg('y', _at(22, 10, yesterday: true), body: 'late one'),
        _msg('a', _at(14, 2), mine: true, body: 'mine'),
      ],
    );
    await t.longPress(find.text('late one'));
    await t.pump();
    expect(find.text('Sent yesterday 22:10 · deletes today 22:10'), findsOneWidget);
    await t.longPress(find.text('mine'));
    await t.pump();
    expect(find.text('Sent 14:02 · deletes tomorrow 14:02'), findsOneWidget);
    expect(find.textContaining('deletes today'), findsNothing, reason: 'one at a time');
  });

  testWidgets('app pause pauses (no close); resume resumes; pop closes', (t) async {
    final th = await _pump(t, messages: [_msg('f', _at(14, 0), mine: true, delivery: ChatDelivery.failed)]);
    void go(List<AppLifecycleState> states) => states.forEach(t.binding.handleAppLifecycleStateChanged);
    go([AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]);
    await t.pump();
    expect((th.pauses, th.closes), (1, 0));
    go([AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]);
    await t.pump();
    expect((th.resumes, th.closes), (1, 0));
    expect(find.text('Not sent · Tap to retry'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    expect(th.closes, 1);
  });

  for (final scale in [2.0, 3.0]) {
    testWidgets('text at ${scale}x: no overflow, the ring stays 44 px with a bolder number', (t) async {
      await _pump(
        t,
        scale: scale,
        userId: 'big$scale', // with the tip card
        name: 'Bartholomew Montgomery-Fitzgerald the Third',
        messages: [
          _msg('a', _at(14, 0), body: 'A long message that has to wrap over several lines at this size ' * 3),
          _msg('b', _at(14, 1), mine: true, delivery: ChatDelivery.failed),
        ],
      );
      await t.enterText(find.byType(TextField), 'a' * 460);
      await t.pump();
      expect(t.takeException(), isNull);
      expect(find.byKey(const ValueKey('chatTip')), findsOneWidget);
      expect(t.getSize(find.byType(PairRing)), const Size(44, 44));
      final number = t.widget<Text>(find.descendant(of: find.byType(PairRing), matching: find.text('14')));
      expect(number.style!.fontWeight, FontWeight.w900);
      final name = t.widget<Text>(
        find.descendant(of: find.byType(AppBar), matching: find.textContaining('Bartholomew')),
      );
      expect((name.maxLines, name.overflow), (1, TextOverflow.ellipsis));
    });
  }

  testWidgets('spoken labels: bubbles as one item, ticks, ring, header, Send', (t) async {
    final sem = t.ensureSemantics();
    final th = await _pump(
      t,
      messages: [
        _msg('a', _at(14, 0), body: 'hi there'),
        _msg('b', _at(14, 1), mine: true, body: 'yo'),
        _msg('c', _at(14, 2), mine: true, body: 'wait', delivery: ChatDelivery.failed),
      ],
    );
    th.buddyLastReadAt = _at(14, 1);
    th.changed();
    await t.pump();
    expect(find.bySemanticsLabel('Sam: hi there. 14:00.'), findsOneWidget);
    expect(find.bySemanticsLabel('You: yo. 14:01. Seen.'), findsOneWidget);
    expect(find.bySemanticsLabel('You: wait. 14:02. Not sent. Double tap to retry.'), findsOneWidget);
    expect(t.widgetList<ChatTicks>(find.byType(ChatTicks)).map((x) => x.seen), [
      true,
    ], reason: 'the failed one has no tick');
    expect(find.bySemanticsLabel(pairRingLabel('Sam', 14, meIn: false, buddyIn: true)), findsOneWidget);
    expect(find.bySemanticsLabel('Sam. Opens profile.'), findsOneWidget);
    expect(find.bySemanticsLabel('Send'), findsOneWidget);
    sem.dispose();
  });

  testWidgets('ChatTicks speak Sent and Seen', (t) async {
    final sem = t.ensureSemantics();
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.fromAccent(AccentPalette.emeraldInk),
        home: const Row(children: [ChatTicks(seen: false), ChatTicks(seen: true)]),
      ),
    );
    expect(find.bySemanticsLabel('Sent'), findsOneWidget);
    expect(find.bySemanticsLabel('Seen'), findsOneWidget);
    sem.dispose();
  });

  testWidgets('nothing orange but Send', (t) async {
    final th = await _pump(
      t,
      userId: 'u3',
      messages: [
        _msg('a', _at(14, 0)),
        _msg('b', _at(14, 1), mine: true),
        _msg('c', _at(14, 2), mine: true, delivery: ChatDelivery.sending),
        _msg('d', _at(14, 3), mine: true, delivery: ChatDelivery.failed),
      ],
    );
    await t.enterText(find.byType(TextField), 'a' * 460);
    th.rateLimitedUntil = _now.add(const Duration(minutes: 5));
    th.buddyLastReadAt = _at(14, 1);
    th.changed();
    await t.pump();
    final orange = {_c.streakOrange, _c.actionDeep};
    final send = find.byKey(const ValueKey('chatSend'));
    final colors = <Color?>[
      for (final w in t.widgetList<Text>(find.byType(Text))) w.style?.color,
      for (final w in t.widgetList<Icon>(find.byType(Icon))) w.color,
      for (final w in t.widgetList<Container>(find.byType(Container)))
        if (w.decoration case BoxDecoration(:final color, :final border)) ...[
          color,
          if (border is Border) border.top.color,
        ],
      for (final w in t.widgetList<Material>(find.byType(Material)))
        if (!find.byWidget(w).evaluate().any((e) => send.evaluate().contains(e))) w.color,
    ];
    expect(colors.where(orange.contains), isEmpty);

    th.rateLimitedUntil = null;
    th.changed();
    await t.enterText(find.byType(TextField), 'ok');
    await t.pump();
    expect(_sendColor(t), _c.actionDeep);
  });

  testWidgets('prints nothing, and the page has no print or log calls', (t) async {
    final logs = <String?>[];
    final saved = debugPrint;
    debugPrint = (m, {wrapWidth}) => logs.add(m);
    try {
      final th = await _pump(t, messages: [_msg('f', _at(14, 0), mine: true, delivery: ChatDelivery.failed)]);
      await t.enterText(find.byType(TextField), 'secret words');
      await t.pump();
      await t.tap(find.byKey(const ValueKey('chatSend')));
      await t.tap(find.text('Not sent · Tap to retry'));
      await t.pump();
      expect(th.sent, ['secret words']);
    } finally {
      debugPrint = saved;
    }
    expect(logs, isEmpty);
    final src = File('lib/pages/chat_thread_page.dart').readAsStringSync();
    expect(RegExp(r'\bprint\(|debugPrint|debugLog|\blog\(').hasMatch(src), isFalse);
  });
}
