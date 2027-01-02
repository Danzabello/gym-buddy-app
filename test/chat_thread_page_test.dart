import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/home/scene_colors.dart';
import 'package:gym_buddy_app/pages/chat_thread_page.dart';
import 'package:gym_buddy_app/services/chat_cards.dart';
import 'package:gym_buddy_app/services/chat_service.dart';
import 'package:gym_buddy_app/services/handshake_service.dart';
import 'package:gym_buddy_app/services/tab_refresh.dart';
import 'package:gym_buddy_app/theme/app_theme.dart';
import 'package:gym_buddy_app/widgets/buddy_chat_row.dart' show pairRingLabel;
import 'package:gym_buddy_app/widgets/chat_options.dart';
import 'package:gym_buddy_app/widgets/pair_ring.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/midnight_background.dart';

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
  int loads = 0;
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

/// The safety calls the options sheet, the dialogs and the menu make.
class _FakeChat implements ChatService {
  Map<String, DateTime?> mutes = {};
  bool ok = true, muteReadFails = false;
  ChatReportStatus reportAnswer = ChatReportStatus.reported;
  final calls = <String>[];

  @override
  DateTime serverNow() => _now;
  @override
  Future<Map<String, DateTime?>> loadMutes() async => muteReadFails ? throw const SocketException('down') : mutes;
  @override
  Future<bool> mute(String buddyId, ChatMuteFor howLong) async {
    calls.add('mute $buddyId ${howLong.name}');
    return ok;
  }

  @override
  Future<bool> unmute(String buddyId) async {
    calls.add('unmute $buddyId');
    return ok;
  }

  @override
  Future<bool> block(String userId) async {
    calls.add('block $userId');
    return ok;
  }

  @override
  Future<ChatReportStatus> report({required String messageId, required ChatReportReason reason, String? note}) async {
    calls.add('report $messageId ${reason.name} $note');
    return reportAnswer;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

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

ChatInviteCard _invite(String id, {bool sentByMe = false, bool accepted = false, DateTime? sentAt}) => ChatInviteCard(
  sentAt ?? _at(12, 0),
  id: id,
  type: 'Upper body',
  plannedAt: DateTime(2026, 12, 10, 18), // a Thursday
  minutes: 60,
  sentByMe: sentByMe,
  accepted: accepted,
);

final _allCards = <ChatCard>[
  _invite('w1'),
  ChatCheckInCard(_at(13, 0), mine: true, meIn: true, buddyIn: false),
  ChatCheckInCard(_at(13, 5), mine: false, meIn: true, buddyIn: true),
  ChatBothInLine(_at(13, 5), streak: 30),
  ChatTogetherLine(_at(13, 5)),
  ChatStreakEndedLine(_at(13, 6), 14),
];

/// Records the handshake calls; [answers] by function name.
class _Rpc {
  final calls = <(String, Map<String, dynamic>)>[];
  final answers = <String, Map<String, dynamic>>{};
  Future<dynamic> call(String fn, Map<String, dynamic> p) async {
    calls.add((fn, p));
    return answers[fn] ?? const {'state': 'ok'};
  }
}

Future<_FakeThread> _pump(
  WidgetTester t, {
  List<ChatMessage> messages = const [],
  ChatThreadStatus status = ChatThreadStatus.open,
  String? userId,
  double scale = 1,
  String name = 'Sam',
  Future<List<ChatCard>> Function()? loadCards,
  HandshakeService? handshake,
  ChatService? chat,
  int? streak = 14,
  AccentPalette palette = AccentPalette.emeraldInk,
  bool still = false,
}) async {
  final th = _FakeThread(status: status)..messages = [...messages];
  await t.pumpWidget(
    MaterialApp(
      theme: AppTheme.fromAccent(palette),
      builder: (ctx, child) => MediaQuery(
        data: MediaQuery.of(ctx).copyWith(
          alwaysUse24HourFormat: true,
          textScaler: TextScaler.linear(scale),
          disableAnimations: still,
        ),
        child: child!,
      ),
      home: ChatThreadPage(
        thread: th,
        buddy: {'id': _sam, 'display_name': name},
        avatar: const SizedBox.square(dimension: 36),
        streak: streak,
        meIn: false,
        buddyIn: true,
        meColor: _c.avatarRing,
        buddyColor: _c.avatarRing,
        userId: userId,
        now: () => _now,
        loadCards: loadCards,
        handshake: handshake,
        chat: chat,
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
        ChatCardEntry() => 'card',
      };
      expect(e.map(show), ['Yesterday', 'y', 'time y', 'Today', 'a', 'b', 'time b', 'c', 'time c', 'd', 'time d']);
    });

    test('a card sits in time order and ends a group; an old invite gets its date', () {
      final e = chatEntries(
        [_msg('a', _at(13, 0)), _msg('b', _at(13, 10))],
        buddyId: _sam,
        now: _now,
        cards: [
          _invite('old', sentAt: DateTime(2026, 12, 6, 9)),
          ChatCheckInCard(_at(13, 5), mine: false, meIn: false, buddyIn: true),
        ],
      );
      String show(ChatEntry x) => switch (x) {
        ChatDayLabel(:final text) => text,
        ChatBubbleEntry(:final message) => message.id,
        ChatGroupTime(:final last) => 'time ${last.id}',
        ChatCardEntry(:final card) => card is ChatInviteCard ? 'invite' : 'check-in',
      };
      expect(e.map(show), ['Sun 6 Dec', 'invite', 'Today', 'a', 'time a', 'check-in', 'b', 'time b']);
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

  testWidgets('ticks: one muted for sent, two green for seen', (t) async {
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
      [(Icons.done_all, const Color(0xFF34D399)), (Icons.done, MidnightColors.muted)],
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
    expect(_sendColor(t), MidnightColors.card);
    expect(find.byKey(const ValueKey('chatCounter')), findsNothing);

    await t.enterText(find.byType(TextField), 'a' * 449);
    await t.pump();
    expect(find.byKey(const ValueKey('chatCounter')), findsNothing);
    expect(_sendColor(t), MidnightColors.text);

    await t.enterText(find.byType(TextField), 'a' * 450);
    await t.pump();
    expect(find.text('50 left'), findsOneWidget);

    await t.enterText(find.byType(TextField), 'a' * 503);
    await t.pump();
    expect(find.text('3 too many'), findsOneWidget);
    expect(_sendColor(t), MidnightColors.card);
    await t.tap(find.byKey(const ValueKey('chatSend')));
    expect(th.sent, isEmpty);
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text.length, 503, reason: 'never cut');

    await t.enterText(find.byType(TextField), 'hi\nthere');
    th.rateLimitedUntil = _now.add(const Duration(seconds: 20));
    th.changed();
    await t.pump();
    expect(_sendColor(t), MidnightColors.card);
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
      expect(_sendColor(t), MidnightColors.card);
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
    expect(find.text("Messages disappear 24 h after they're sent"), findsOneWidget);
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
        _msg('y', _at(22, 10, yesterday: true), body: 'late one', mine: true),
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

  group('options, block and report (6c)', () {
    late _FakeChat chat;
    setUp(() => chat = _FakeChat());

    void phone(WidgetTester t) {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
    }

    Future<void> openSheet(WidgetTester t) async {
      await t.tap(find.byIcon(Icons.more_horiz_rounded));
      await t.pumpAndSettle();
    }

    Future<void> tapText(WidgetTester t, String text) async {
      await t.ensureVisible(find.text(text));
      await t.tap(find.text(text));
      await t.pumpAndSettle();
    }

    /// The titles of the radio options that are on.
    List<String> chosen(WidgetTester t) => [
      for (final title in ['For 8 hours', 'For 1 week', 'Until I turn it back on'])
        if (find
            .descendant(
              of: find.ancestor(of: find.text(title), matching: find.byType(InkWell)),
              matching: find.byIcon(Icons.radio_button_checked),
            )
            .evaluate()
            .isNotEmpty)
          title,
    ];

    test('muted line rounds up; the preselected option follows the time left', () {
      DateTime left(Duration d) => _now.add(d);
      expect(chatMutedLine(null, _now), 'Muted until you turn it back on');
      expect(chatMutedLine(left(const Duration(minutes: 5)), _now), 'Muted for 1 more hour');
      expect(chatMutedLine(left(const Duration(hours: 8)), _now), 'Muted for 8 more hours');
      expect(chatMutedLine(left(const Duration(hours: 24)), _now), 'Muted for 24 more hours');
      expect(chatMutedLine(left(const Duration(hours: 25)), _now), 'Muted for 2 more days');
      expect(chatMutedLine(left(const Duration(days: 7)), _now), 'Muted for 7 more days');
      expect(chatMuteChoice(null, _now), ChatMuteFor.untilOff);
      expect(chatMuteChoice(left(const Duration(hours: 8)), _now), ChatMuteFor.eightHours);
      expect(chatMuteChoice(left(const Duration(hours: 9)), _now), ChatMuteFor.oneWeek);
    });

    testWidgets('⋯ opens the sheet; not muted: nothing selected, no Unmute', (t) async {
      phone(t);
      await _pump(t, chat: chat);
      expect(
        t.getSize(find.ancestor(of: find.byIcon(Icons.more_horiz_rounded), matching: find.byType(IconButton))).height,
        greaterThanOrEqualTo(44),
      );
      await openSheet(t);
      for (final text in [
        'View profile',
        'Current and best streak',
        'Invite to workout',
        'Schedule a session together',
        'Mute notifications',
        'Messages still arrive, no buzz',
        'Mute for',
        'Report a message',
        'Long-press the message to report it',
        'Block Sam',
        'Also removes them as your buddy',
        'Remove buddy',
        'Deletes your shared streak',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(find.text('Unmute'), findsNothing);
      expect(chosen(t), isEmpty);
      expect(t.widget<Text>(find.text('Block Sam')).style!.color, _c.danger);
      for (final row in find.descendant(of: find.byType(BottomSheet), matching: find.byType(InkWell)).evaluate()) {
        expect(row.size!.height, greaterThanOrEqualTo(56));
      }
    });

    for (final (option, howLong, toast) in [
      ('For 8 hours', 'eightHours', 'Muted for 8 hours'),
      ('For 1 week', 'oneWeek', 'Muted for 1 week'),
      ('Until I turn it back on', 'untilOff', 'Muted until you turn it back on'),
    ]) {
      testWidgets('"$option" mutes at once, closes and says so', (t) async {
        phone(t);
        await _pump(t, chat: chat);
        await openSheet(t);
        await tapText(t, option);
        expect(chat.calls, ['mute $_sam $howLong']);
        expect(find.byType(BottomSheet), findsNothing);
        expect(find.text(toast), findsOneWidget);
      });
    }

    testWidgets('muted: the option is preselected and Unmute clears it', (t) async {
      phone(t);
      chat.mutes = {_sam: _now.add(const Duration(days: 3))};
      await _pump(t, chat: chat);
      await openSheet(t);
      expect(chosen(t), ['For 1 week']);
      expect(find.text('Muted for 3 more days'), findsOneWidget);
      await tapText(t, 'Unmute');
      expect(chat.calls, ['unmute $_sam']);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('Unmuted'), findsOneWidget);
    });

    testWidgets('muted until turned off preselects the last option', (t) async {
      phone(t);
      chat.mutes = {_sam: null};
      await _pump(t, chat: chat);
      await openSheet(t);
      expect(chosen(t), ['Until I turn it back on']);
    });

    testWidgets('a failed mute or mute read says so in the sheet, which stays', (t) async {
      phone(t);
      chat
        ..ok = false
        ..muteReadFails = true;
      await _pump(t, chat: chat);
      await openSheet(t);
      expect(find.text("Couldn't check your mute setting. You can still choose one."), findsOneWidget);
      await tapText(t, 'For 1 week');
      expect(find.text("Couldn't mute Sam. Please try again."), findsOneWidget);
      expect(find.byType(BottomSheet), findsOneWidget);
      await tapText(t, 'For 1 week');
      expect(chat.calls, hasLength(2), reason: 'it can be tried again');
    });

    testWidgets('"Report a message" closes the sheet and explains', (t) async {
      phone(t);
      await _pump(t, chat: chat);
      await openSheet(t);
      await tapText(t, 'Report a message');
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('Long-press a message from Sam to report it.'), findsOneWidget);
      expect(chat.calls, isEmpty);
    });

    testWidgets('long-press on their message: its times, Copy and Report; on mine: no menu', (t) async {
      phone(t);
      String? copied;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
        return null;
      });
      addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await _pump(
        t,
        chat: chat,
        messages: [
          _msg('a', _at(14, 2), body: 'theirs'),
          _msg('b', _at(14, 3), mine: true, body: 'mine'),
        ],
      );
      await t.longPress(find.text('mine'));
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.text('Report'), findsNothing);

      await t.longPress(find.text('theirs'));
      await t.pumpAndSettle();
      expect(find.text('Sent 14:02 · deletes tomorrow 14:02'), findsOneWidget);
      expect(t.widget<Text>(find.text('Report')).style!.color, _c.danger);
      await tapText(t, 'Copy');
      expect(copied, 'theirs');
      expect(find.text('Copied'), findsOneWidget);
    });

    Future<void> openReport(WidgetTester t, {ChatThreadStatus status = ChatThreadStatus.open}) async {
      phone(t);
      await _pump(
        t,
        chat: chat,
        status: status,
        messages: [_msg('a', _at(14, 2), body: 'theirs')],
      );
      await t.longPress(find.text('theirs'));
      await t.pumpAndSettle();
      await tapText(t, 'Report');
      expect(find.text('Report this message?'), findsOneWidget);
      expect(find.textContaining("Sam won't be told."), findsOneWidget);
    }

    for (final (answer, text, closes) in [
      (ChatReportStatus.reported, 'Reported. Thank you.', true),
      (ChatReportStatus.alreadyReported, 'You already reported this message.', true),
      (ChatReportStatus.messageGone, "This message is no longer available, so it can't be reported.", true),
      (ChatReportStatus.rateLimited, "You've sent a lot of reports today. Try again tomorrow.", true),
      (ChatReportStatus.offline, 'No connection. Please try again.', false),
      (ChatReportStatus.error, "Couldn't send your report. Please try again.", false),
    ]) {
      testWidgets('report, ${answer.name}: a plain sentence', (t) async {
        chat.reportAnswer = answer;
        await openReport(t);
        await tapText(t, 'Report');
        expect(chat.calls, ['report a other null']);
        expect(find.text(text), findsOneWidget);
        expect(find.byType(ChatReportDialog), closes ? findsNothing : findsOneWidget);
      });
    }

    testWidgets('report: Cancel sends nothing; an ended thread can still report', (t) async {
      await openReport(t, status: ChatThreadStatus.ended);
      await tapText(t, 'Cancel');
      expect(chat.calls, isEmpty);
      expect(find.byType(ChatReportDialog), findsNothing);
    });

    String body(WidgetTester t) => t
        .widgetList<Text>(find.descendant(of: find.byType(ChatBlockDialog), matching: find.byType(Text)))
        .map((w) => w.textSpan?.toPlainText() ?? '')
        .firstWhere((s) => s.isNotEmpty);

    Future<void> openBlock(WidgetTester t, {int? streak = 14, ChatThreadStatus status = ChatThreadStatus.open}) async {
      phone(t);
      await _pump(t, chat: chat, streak: streak, status: status);
      await openSheet(t);
      await tapText(t, 'Block Sam');
    }

    testWidgets('block dialog: wording with the bold streak number, the ended ring; Cancel does nothing', (t) async {
      await openBlock(t);
      expect(find.text('Block Sam?'), findsOneWidget);
      expect(
        body(t),
        "This removes them as your buddy and ends your 14-day streak. They can't message you or add you again. "
        "You can unblock in Settings, but the streak won't come back.",
      );
      final span = t.widgetList<Text>(find.byType(Text)).firstWhere((w) => w.textSpan != null).textSpan! as TextSpan;
      expect((span.children![1] as TextSpan).text, '14');
      expect((span.children![1] as TextSpan).style!.fontWeight, FontWeight.w800);
      final ring = t.widget<PairRing>(
        find.descendant(of: find.byType(ChatBlockDialog), matching: find.byType(PairRing)),
      );
      expect((ring.size, ring.ended), (96, true));
      expect(find.byKey(const ValueKey('blockZero')), findsOneWidget);
      final red = t.widget<FilledButton>(find.byType(FilledButton));
      expect(red.style!.backgroundColor!.resolve({}), _c.danger);

      await tapText(t, 'Cancel');
      expect(find.byType(ChatBlockDialog), findsNothing);
      expect(find.byType(ChatThreadPage), findsOneWidget);
      expect(chat.calls, isEmpty);
    });

    for (final streak in [0, null]) {
      testWidgets('block dialog with streak $streak promises no streak', (t) async {
        await openBlock(t, streak: streak);
        expect(
          body(t),
          "This removes them as your buddy. They can't message you or add you again. "
          "You can unblock in Settings, but that won't add them back.",
        );
      });
    }

    testWidgets('"Mute instead" closes the dialog and opens the sheet', (t) async {
      await openBlock(t);
      await tapText(t, 'Mute instead');
      expect(find.byType(ChatBlockDialog), findsNothing);
      expect(find.text('Mute notifications'), findsOneWidget);
      expect(chat.calls, isEmpty);
    });

    testWidgets('a failed block stays in the dialog with a plain sentence', (t) async {
      chat.ok = false;
      await openBlock(t);
      await tapText(t, 'Block and remove');
      expect(chat.calls, ['block $_sam']);
      expect(find.text("Couldn't block Sam. Please try again."), findsOneWidget);
      expect(find.byType(ChatBlockDialog), findsOneWidget);
    });

    testWidgets('no longer buddies: no mute, invite or remove in the sheet, and the block says only what it does', (t) async {
      await openBlock(t, status: ChatThreadStatus.ended);
      expect(body(t), "They can't message you or add you again. You can unblock in Settings.");
      expect(find.text('Block'), findsOneWidget);
      expect(find.text('Mute instead'), findsNothing);
      await tapText(t, 'Cancel');
      await openSheet(t);
      expect(find.text('Mute notifications'), findsNothing);
      expect(find.text('For 8 hours'), findsNothing);
      expect(find.text('Invite to workout'), findsNothing);
      expect(find.text('Remove buddy'), findsNothing);
      expect(find.text('Also removes them as your buddy'), findsNothing);
      expect(find.text('Report a message'), findsOneWidget);
    });

    testWidgets('spoken labels: ⋯, every row and radio, the dialog ring', (t) async {
      final sem = t.ensureSemantics();
      phone(t);
      chat.mutes = {_sam: _now.add(const Duration(hours: 5))};
      await _pump(t, chat: chat);
      expect(find.bySemanticsLabel('Chat options'), findsOneWidget);
      await openSheet(t);
      for (final label in [
        'View profile. Current and best streak.',
        'Invite to workout. Schedule a session together.',
        'Mute notifications. Messages still arrive, no buzz.',
        'Unmute Sam. Muted for 5 more hours.',
        'Report a message. Long-press the message to report it.',
        'Block Sam. Also removes them as your buddy.',
        'Remove buddy. Deletes your shared streak.',
      ]) {
        expect(find.bySemanticsLabel(label), findsOneWidget, reason: label);
      }
      for (final (label, on) in [
        ('Mute for 8 hours', true),
        ('Mute for 1 week', false),
        ('Mute until I turn it back on', false),
      ]) {
        expect(
          t.getSemantics(find.bySemanticsLabel(label)),
          isSemantics(
            label: label,
            isInMutuallyExclusiveGroup: true,
            hasCheckedState: true,
            isChecked: on,
            hasTapAction: true,
          ),
        );
      }
      await tapText(t, 'Block Sam');
      expect(find.bySemanticsLabel('Streak ends at 0'), findsOneWidget);
      sem.dispose();
    });

    for (final scale in [2.0, 3.0]) {
      testWidgets('text at ${scale}x: sheet, dialogs and menu fit, names are cut', (t) async {
        phone(t);
        chat
          ..ok = false
          ..mutes = {_sam: null};
        await _pump(
          t,
          chat: chat,
          scale: scale,
          name: 'Bartholomew Montgomery-Fitzgerald the Third of Somewhere Far',
          messages: [_msg('a', _at(14, 2), body: 'hey')],
        );
        await openSheet(t);
        expect(t.takeException(), isNull);
        final row = find.textContaining('Block Bartholomew');
        expect(t.widget<Text>(row).overflow, TextOverflow.ellipsis);
        await t.ensureVisible(row);
        await t.tap(row);
        await t.pumpAndSettle();
        expect(t.widget<Text>(find.textContaining('Block Bartholomew')).overflow, TextOverflow.ellipsis);
        await tapText(t, 'Block and remove');
        expect(t.takeException(), isNull);
        await tapText(t, 'Cancel');
        await t.longPress(find.text('hey'));
        await t.pumpAndSettle();
        await tapText(t, 'Report');
        expect(find.byType(ChatReportDialog), findsOneWidget);
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('nothing orange in the sheet, the menu or the dialogs; nothing printed', (t) async {
      final logs = <String?>[];
      final saved = debugPrint;
      debugPrint = (m, {wrapWidth}) => logs.add(m);
      final orange = {_c.streakOrange, _c.actionDeep};
      void check() {
        final colors = <Color?>[
          for (final w in t.widgetList<Text>(find.byType(Text))) w.style?.color,
          for (final w in t.widgetList<Icon>(find.byType(Icon))) w.color,
          for (final w in t.widgetList<Material>(find.byType(Material))) w.color,
          for (final w in t.widgetList<Container>(find.byType(Container)))
            if (w.decoration case BoxDecoration(:final color)) color,
        ];
        expect(colors.where(orange.contains), isEmpty);
      }

      try {
        chat.mutes = {_sam: null};
        await openReport(t);
        check();
        await tapText(t, 'Cancel');
        await t.longPress(find.text('theirs'));
        await t.pumpAndSettle();
        check();
        await tapText(t, 'Copy');
        await openSheet(t);
        check();
        await tapText(t, 'Block Sam');
        check();
        chat.ok = false;
        await tapText(t, 'Block and remove');
        check();
      } finally {
        debugPrint = saved;
      }
      expect(logs, isEmpty);
      for (final f in ['lib/widgets/chat_options.dart', 'lib/pages/chat_settings_page.dart']) {
        expect(RegExp(r'\bprint\(|debugPrint|debugLog|\blog\(').hasMatch(File(f).readAsStringSync()), isFalse);
      }
    });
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

  testWidgets('nothing orange, Send included', (t) async {
    final th = await _pump(
      t,
      userId: 'u3',
      loadCards: () async => _allCards,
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
    final colors = <Color?>[
      for (final w in t.widgetList<Text>(find.byType(Text))) w.style?.color,
      for (final w in t.widgetList<Icon>(find.byType(Icon))) w.color,
      for (final w in t.widgetList<Container>(find.byType(Container)))
        if (w.decoration case BoxDecoration(:final color, :final border)) ...[
          color,
          if (border is Border) border.top.color,
        ],
      for (final w in t.widgetList<Material>(find.byType(Material))) w.color,
    ];
    expect(colors.where(orange.contains), isEmpty);

    th.rateLimitedUntil = null;
    th.changed();
    await t.enterText(find.byType(TextField), 'ok');
    await t.pump();
    expect(_sendColor(t), MidnightColors.text);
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

  group('cards (6b-2)', () {
    testWidgets('check-ins, lines and an invite in time order; mine right, theirs left', (t) async {
      final sem = t.ensureSemantics();
      await _pump(t, loadCards: () async => _allCards, messages: [_msg('m', _at(13, 3), body: 'on my way')]);
      expect(_texts(t), containsAllInOrder([
        'WORKOUT INVITE',
        'Upper body',
        'Thu 18:00 · 60 min',
        'You checked in',
        '13:00',
        'on my way',
        'Sam checked in',
        'Both in. Streak is now 30',
        '30 days together',
        'Streak ended at 14. Start a new one today.',
      ]));
      final mine = t.getCenter(find.text('You checked in')).dx, theirs = t.getCenter(find.text('Sam checked in')).dx;
      expect(mine, greaterThan(theirs));
      expect(find.bySemanticsLabel('You checked in. 13:00.'), findsOneWidget);
      expect(find.bySemanticsLabel('Sam checked in. 13:05.'), findsOneWidget);
      expect(find.bySemanticsLabel('Workout invite. Upper body. Thu 18:00 · 60 min. Sam invited you.'), findsOneWidget);
      final rings = t.widgetList<PairRing>(find.byType(PairRing)).where((r) => r.size == 36);
      expect([for (final r in rings) (r.streak, r.meIn, r.buddyIn)], containsAll([(null, true, false), (null, true, true)]));
      expect(find.text('No messages yet. Say hi to Sam.'), findsNothing);
      sem.dispose();
    });

    testWidgets('Join, overlap warning, Join anyway (force); Can\'t declines', (t) async {
      final rpc = _Rpc()
        ..answers['accept_workout_invite'] = {
          'state': 'overlap',
          'with_name': 'Leg day',
          'with_planned_at': DateTime(2026, 12, 10, 18, 30).toIso8601String(),
        };
      var loads = 0;
      await _pump(t, handshake: HandshakeService(rpc: rpc.call), loadCards: () async {
        loads++;
        return [_invite('w1')];
      });
      expect(loads, 1);
      await t.tap(find.text('Join'));
      await t.pumpAndSettle();
      expect([rpc.calls.last.$1, rpc.calls.last.$2], ['accept_workout_invite', {'p_workout_id': 'w1', 'p_force': false}]);
      expect(find.textContaining('Overlaps with Leg day at 18:30.'), findsOneWidget);
      expect(loads, 2, reason: 'cards reload after each answer');
      rpc.answers.remove('accept_workout_invite');
      await t.tap(find.text('Join anyway'));
      await t.pumpAndSettle();
      expect([rpc.calls.last.$1, rpc.calls.last.$2], ['accept_workout_invite', {'p_workout_id': 'w1', 'p_force': true}]);
      expect(find.textContaining('Overlaps with'), findsNothing);
      await t.tap(find.text("Can't"));
      await t.pumpAndSettle();
      expect([rpc.calls.last.$1, rpc.calls.last.$2], ['decline_workout_invite', {'p_workout_id': 'w1'}]);
    });

    testWidgets('after joining: You\'re in and Can\'t make it; sent: no buttons', (t) async {
      final rpc = _Rpc();
      await _pump(t, handshake: HandshakeService(rpc: rpc.call), loadCards: () async => [
        _invite('in', accepted: true),
        _invite('wait', sentByMe: true, sentAt: _at(12, 10)),
        _invite('ok', sentByMe: true, accepted: true, sentAt: _at(12, 20)),
      ]);
      expect(find.text("You're in"), findsOneWidget);
      expect(find.text('Waiting for Sam'), findsOneWidget);
      expect(find.text('Sam is in'), findsOneWidget);
      expect(find.text('Join'), findsNothing);
      expect(find.text("Can't"), findsNothing);
      await t.tap(find.text("Can't make it"));
      await t.pumpAndSettle();
      expect([rpc.calls.single.$1, rpc.calls.single.$2], ['cant_make_it', {'p_workout_id': 'in'}]);
      expect(t.getSize(find.widgetWithText(OutlinedButton, "Can't make it")).height, greaterThanOrEqualTo(48));
    });

    testWidgets('an ended thread shows invites without buttons', (t) async {
      await _pump(t, status: ChatThreadStatus.ended, loadCards: () async => [
        _invite('a'),
        _invite('b', accepted: true, sentAt: _at(12, 10)),
      ]);
      expect(find.text('Upper body'), findsNWidgets(2));
      expect(find.byType(FilledButton), findsNothing);
      expect(find.byType(OutlinedButton), findsNothing);
    });

    testWidgets('a failed answer says why, and nothing is stuck', (t) async {
      Future<dynamic> fail(String fn, Map<String, dynamic> p) async =>
          throw const HandshakeError('window_closed');
      await _pump(t, handshake: HandshakeService(rpc: fail), loadCards: () async => [_invite('w1')]);
      await t.tap(find.text('Join'));
      await t.pump();
      expect(find.text('The time for this workout has passed.'), findsOneWidget);
      await t.pumpAndSettle();
      expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Join')).onPressed, isNotNull);
    });

    testWidgets('cards reload on each thread load; a failed load keeps them', (t) async {
      var n = 0;
      final th = await _pump(t, loadCards: () async {
        if (++n == 3) throw Exception('offline');
        return [ChatStreakEndedLine(_at(13, 0), 3 + n)];
      });
      expect(find.text('Streak ended at 4. Start a new one today.'), findsOneWidget);
      th.changed(); // a send or tick: no new load
      await t.pumpAndSettle();
      expect(n, 1);
      th.loads++;
      th.changed();
      await t.pumpAndSettle();
      expect(find.text('Streak ended at 5. Start a new one today.'), findsOneWidget);
      th.loads++;
      th.changed();
      await t.pumpAndSettle();
      expect(n, 3);
      expect(find.text('Streak ended at 5. Start a new one today.'), findsOneWidget);
    });

    testWidgets('+ plans a workout with the buddy; not on an ended thread', (t) async {
      final sem = t.ensureSemantics();
      await _pump(t);
      expect(find.bySemanticsLabel('Plan a workout with Sam'), findsOneWidget);
      expect(t.getSize(find.byKey(const ValueKey('chatPlan'))), const Size(48, 48));
      await _pump(t, status: ChatThreadStatus.ended);
      expect(find.bySemanticsLabel('Plan a workout with Sam'), findsNothing);
      sem.dispose();
    });

    testWidgets('largest text: cards grow, the ring stays 36, nothing overflows', (t) async {
      await _pump(t, scale: 2, loadCards: () async => _allCards);
      expect(t.takeException(), isNull);
      final small = find.byWidgetPredicate((w) => w is PairRing && w.size == 36);
      expect(small, findsNWidgets(2));
      for (final e in small.evaluate()) {
        expect(e.size, const Size(36, 36));
      }
    });

    testWidgets('tip card wording (board)', (t) async {
      await _pump(t, userId: 'u9');
      expect(find.text("Messages here disappear 24 h after they're sent. Your check-ins post here automatically."),
          findsOneWidget);
      expect(find.text('Got it'), findsOneWidget);
    });
  });

  group('midnight', () {
    void phone(WidgetTester t, [Size size = const Size(376, 835)]) {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
    }

    BoxDecoration box(WidgetTester t, Finder inside) =>
        t.widget<Container>(find.ancestor(of: inside, matching: find.byType(Container)).first).decoration!
            as BoxDecoration;
    Color edge(BoxDecoration d) => (d.border! as Border).top.color;

    const card = Color(0xFF1C2840), cream = Color(0xFFF8E7C9), muted = Color(0xFFAAB9D4), red = Color(0xFFF87171);
    const bar = Color(0xD1111A2B), barLine = Color(0x1FF8E7C9);
    const cream14 = Color(0x24F8E7C9), cream20 = Color(0x33F8E7C9);

    testWidgets('lies on the night picture, which the keyboard leaves alone', (t) async {
      phone(t);
      await _pump(t, palette: AccentPalette.signalBlue);
      await expectNightBehind(t);
    });

    // Signal Blue is a light skin: nothing of it may show.
    for (final palette in [AccentPalette.emeraldInk, AccentPalette.signalBlue]) {
      testWidgets('the page as in the mockup, on ${palette.name}', (t) async {
        phone(t);
        await _pump(
          t,
          palette: palette,
          loadCards: () async => _allCards,
          messages: [_msg('a', _at(14, 0), body: 'theirs'), _msg('b', _at(14, 5), mine: true, body: 'mine')],
        );
        final top = t.widget<AppBar>(find.byType(AppBar));
        expect((top.backgroundColor, (top.shape! as Border).bottom.color), (bar, barLine));
        final bottom =
            t.widget<Container>(find.byKey(const ValueKey('chatBottomBar'))).decoration! as BoxDecoration;
        expect((bottom.color, edge(bottom)), (bar, barLine));
        expect(t.getRect(find.byKey(const ValueKey('chatBottomBar'))).bottomRight, const Offset(376, 835));

        const r20 = Radius.circular(20), r6 = Radius.circular(6);
        final theirs = box(t, find.text('theirs')), mine = box(t, find.text('mine'));
        expect((theirs.color, theirs.border), (card, null));
        expect(theirs.borderRadius,
            const BorderRadius.only(topLeft: r20, topRight: r20, bottomRight: r20, bottomLeft: r6));
        expect((mine.color, mine.border), (cream, null));
        expect(mine.borderRadius,
            const BorderRadius.only(topLeft: r20, topRight: r20, bottomRight: r6, bottomLeft: r20));
        expect(t.widget<Text>(find.text('theirs')).style!.color, cream);
        expect(t.widget<Text>(find.text('mine')).style!.color, const Color(0xFF111827));
        final time = t.widget<Text>(find.text('14:05')).style!;
        expect((time.fontSize, time.color), (12, muted));

        final pill = t.widget<Container>(find.byKey(const ValueKey('chatPill'))).decoration! as ShapeDecoration;
        expect(pill.color, const Color(0xCC1C2840));
        expect((pill.shape as StadiumBorder).side, BorderSide.none);
        final both = box(t, find.text('Both in. Streak is now 30'));
        expect((both.color, edge(both)), (card, cream20));
        final checkIn = box(t, find.text('You checked in'));
        expect((checkIn.color, checkIn.borderRadius, edge(checkIn)), (card, BorderRadius.circular(20), cream14));

        final plus = t.widget<Material>(find.byKey(const ValueKey('chatPlan')));
        expect((plus.shape! as CircleBorder).side.color, cream20);
        expect(t.getSize(find.byKey(const ValueKey('chatPlan'))), const Size(48, 48));
        expect(t.getSize(find.byKey(const ValueKey('chatSend'))), const Size(48, 48));
        final field = t.widget<TextField>(find.byType(TextField)).decoration!;
        expect(t.getSize(find.byType(TextField)).height, 48);
        expect((field.fillColor, field.enabledBorder!.borderSide), (card, BorderSide.none));
        expect((field.enabledBorder! as OutlineInputBorder).borderRadius, BorderRadius.circular(24));
      });

      testWidgets('invite card, options sheet and dialogs, on ${palette.name}', (t) async {
        phone(t);
        final chat = _FakeChat();
        await _pump(t, palette: palette, chat: chat, loadCards: () async => [_invite('w1')]);
        final invite = find.byKey(const ValueKey('invite-w1'));
        final look = t.widget<Container>(invite).decoration! as BoxDecoration;
        expect((look.color, look.borderRadius, edge(look)), (card, BorderRadius.circular(20), cream14));
        expect(t.getSize(find.descendant(of: invite, matching: find.byType(DecoratedBox)).first).width, 264);
        expect(t.getTopLeft(find.text('Upper body')).dx - t.getTopLeft(invite).dx, inInclusiveRange(16, 17));
        expect(t.widget<Text>(find.text('WORKOUT INVITE')).style!.color, const Color(0xFFFBBF24));
        for (final button in [
          find.widgetWithText(FilledButton, 'Join'),
          find.widgetWithText(OutlinedButton, "Can't"),
        ]) {
          expect(t.getSize(button).height, greaterThanOrEqualTo(48));
        }

        await t.tap(find.byIcon(Icons.more_horiz_rounded));
        await t.pumpAndSettle();
        expect(t.widget<BottomSheet>(find.byType(BottomSheet)).backgroundColor, const Color(0xFF111A2B));
        var y = 0.0;
        for (final title in [
          'View profile',
          'Invite to workout',
          'Mute notifications',
          'Report a message',
          'Block Sam',
          'Remove buddy',
        ]) {
          expect(t.getTopLeft(find.text(title)).dy, greaterThan(y), reason: title);
          y = t.getTopLeft(find.text(title)).dy;
          final danger = ['Report a message', 'Block Sam', 'Remove buddy'].contains(title);
          expect(t.widget<Text>(find.text(title)).style!.color, danger ? red : cream, reason: title);
          final row = find.ancestor(of: find.text(title), matching: find.byType(InkWell));
          expect(t.widget<Icon>(find.descendant(of: row, matching: find.byType(Icon))).color, danger ? red : muted);
        }
        final line = t.getCenter(find.byType(Divider)).dy;
        expect(line, greaterThan(t.getBottomLeft(find.text('Until I turn it back on')).dy));
        expect(line, lessThan(t.getTopLeft(find.text('Report a message')).dy));

        await t.tap(find.text('Block Sam'));
        await t.pumpAndSettle();
        final dialog = t.widget<Dialog>(find.byType(Dialog));
        expect((dialog.backgroundColor, (dialog.shape! as RoundedRectangleBorder).borderRadius),
            (card, BorderRadius.circular(20)));
        expect(t.widget<Text>(find.text('Block Sam?')).style!.color, cream);
        for (final button in [
          find.widgetWithText(FilledButton, 'Block and remove'),
          find.widgetWithText(OutlinedButton, 'Cancel'),
          find.widgetWithText(TextButton, 'Mute instead'),
        ]) {
          expect(t.getSize(button).height, greaterThanOrEqualTo(48));
        }

        // A toast from inside the sheet keeps the skin's own colours.
        await t.tap(find.text('Mute instead'));
        await t.pumpAndSettle();
        await t.tap(find.text('For 8 hours'));
        await t.pumpAndSettle();
        expect(t.widget<SnackBar>(find.byType(SnackBar)).backgroundColor, AppColors.fromAccent(palette).claySurface);
      });
    }

    testWidgets('a light skin: the back arrow is cream and the status bar icons are light', (t) async {
      phone(t);
      await t.pumpWidget(MaterialApp(
        theme: AppTheme.fromAccent(AccentPalette.signalBlue),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => ChatThreadPage(
                  thread: _FakeThread(),
                  buddy: const {'id': _sam, 'display_name': 'Sam'},
                  avatar: const SizedBox.square(dimension: 36),
                  streak: 14,
                  meIn: false,
                  buddyIn: true,
                  meColor: _c.avatarRing,
                  buddyColor: _c.avatarRing,
                  userId: null,
                  now: () => _now,
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      final arrow = find.descendant(of: find.byType(BackButton), matching: find.byType(Icon));
      expect(IconTheme.of(t.element(arrow)).color, cream);
      expect(SystemChrome.latestStyle!.statusBarIconBrightness, Brightness.light);
    });

    testWidgets('two quick taps on an option close the sheet only, not the chat', (t) async {
      phone(t);
      await _pump(t, chat: _FakeChat());
      await t.tap(find.byIcon(Icons.more_horiz_rounded));
      await t.pumpAndSettle();
      final row = t.widget<InkWell>(
          find.ancestor(of: find.text('Report a message'), matching: find.byType(InkWell)));
      row.onTap!();
      row.onTap!();
      await t.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byType(ChatThreadPage), findsOneWidget);
    });

    testWidgets('reduced motion: the options are up at once', (t) async {
      phone(t);
      await _pump(t, chat: _FakeChat(), still: true);
      await t.tap(find.byIcon(Icons.more_horiz_rounded));
      await t.pump();
      await t.pump();
      expect(t.getRect(find.byType(BottomSheet)).bottom, 835);
    });

    for (final scale in [1.0, 2.0, 3.2]) {
      testWidgets('360 x 640, keyboard open, text x$scale: long messages and a long draft fit', (t) async {
        phone(t, const Size(360, 640));
        t.view.viewInsets = const FakeViewPadding(bottom: 280);
        final th = await _pump(
          t,
          scale: scale,
          name: 'Bartholomew Montgomery-Fitzgerald the Third',
          loadCards: () async => [_invite('w1')],
          messages: [
            _msg('a', _at(14, 0), body: 'A long message that wraps over several lines ' * 3),
            _msg('b', _at(14, 1), mine: true, body: 'x' * 500),
          ],
        );
        expect(t.takeException(), isNull);
        expect(t.getSize(find.ancestor(of: find.text('x' * 500), matching: find.byType(Container)).first).width,
            lessThanOrEqualTo(360 * .78 + .01));
        await t.enterText(find.byType(TextField), 'a line\n' * 30);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(t.getRect(find.byKey(const ValueKey('chatBottomBar'))).bottom, 360, reason: 'on the keyboard');
        expect(find.byKey(const ValueKey('chatSend')).hitTestable(), findsOneWidget);
        th.rateLimitedUntil = _now.add(const Duration(minutes: 20));
        await t.enterText(find.byType(TextField), 'a' * 460); // the counter too
        th.changed();
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
      });

      testWidgets('360 x 640, text x$scale: cards, options and dialogs fit', (t) async {
        phone(t, const Size(360, 640));
        final chat = _FakeChat()..mutes = {_sam: null};
        await _pump(t, scale: scale, chat: chat, loadCards: () async => _allCards);
        expect(t.takeException(), isNull);
        await t.tap(find.byIcon(Icons.more_horiz_rounded));
        await t.pumpAndSettle();
        await t.ensureVisible(find.text('Remove buddy'));
        await t.pumpAndSettle();
        expect(find.text('Remove buddy').hitTestable(), findsOneWidget);
        await t.ensureVisible(find.text('Block Sam'));
        await t.tap(find.text('Block Sam'));
        await t.pumpAndSettle();
        await t.ensureVisible(find.text('Mute instead'));
        await t.pumpAndSettle();
        expect(find.text('Mute instead').hitTestable(), findsOneWidget);
        expect(t.takeException(), isNull);
      });
    }
  });
}
