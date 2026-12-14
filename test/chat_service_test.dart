import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/services/chat_service.dart';
import 'package:gym_buddy_app/services/handshake_service.dart' show ServerClock;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const me = '11111111-1111-4111-8111-111111111111';
const buddy = '22222222-2222-4222-8222-222222222222';
const conv = '44444444-4444-4444-8444-444444444444';

/// A server-side error reply.
class _Err {
  final int status;
  final String message, code;
  const _Err(this.status, this.message, [this.code = 'P0001']);
}

/// A Supabase client whose HTTP goes to [routes] by RPC name (or table).
class _Server {
  final calls = <http.Request>[];
  final routes = <String, Object? Function(Map<String, dynamic> params)>{};
  bool down = false;

  late final SupabaseClient client = SupabaseClient(
    'https://example.supabase.co',
    'anon',
    httpClient: MockClient((req) async {
      calls.add(req);
      if (down) throw const SocketException('down');
      final name = req.url.pathSegments.last;
      final params = req.body.isEmpty ? <String, dynamic>{} : jsonDecode(req.body) as Map<String, dynamic>;
      final r = (routes[name] ?? (_) => null)(params);
      final (status, body) = r is _Err ? (r.status, {'message': r.message, 'code': r.code}) : (200, r);
      return http.Response(jsonEncode(body), status,
          request: req, headers: {'content-type': 'application/json; charset=utf-8'});
    }),
  );

  List<http.Request> to(String name) => calls.where((c) => c.url.pathSegments.last == name).toList();
  Map<String, dynamic> params(http.Request r) => jsonDecode(r.body) as Map<String, dynamic>;
}

/// Stands in for Realtime.
class _Feed {
  final topics = <String>[];
  int left = 0;
  final subs = <void Function()>[];
  void Function()? event, subscribed;

  int get open => topics.length - left;

  ChatLeave call(String topic, void Function() onEvent, void Function() onSubscribed) {
    topics.add(topic);
    event = onEvent;
    subscribed = onSubscribed;
    subs.add(onSubscribed);
    return () => left++;
  }
}

String _iso(DateTime t) => t.toUtc().toIso8601String();

Map<String, dynamic> _msg(String id, DateTime created, {String from = buddy, String to = me, String body = 'hi'}) => {
      'id': id,
      'sender_id': from,
      'recipient_id': to,
      'body': body,
      'created_at': _iso(created),
      'expires_at': _iso(created.add(chatLifetime)),
    };

void main() {
  final t0 = DateTime.utc(2026, 12, 9, 12);

  late _Server server;
  late _Feed feed;
  late ChatService svc;
  // What get_chat_messages answers; tests change it.
  late Map<String, dynamic> conversation;

  ChatService make({Duration firstRetry = const Duration(milliseconds: 20)}) => ChatService(
        client: server.client,
        userId: me,
        join: feed.call,
        clock: ServerClock(() => t0),
        resyncEvery: const Duration(hours: 1),
        retryWindow: const Duration(milliseconds: 300),
        firstRetry: firstRetry,
      );

  setUp(() {
    server = _Server();
    feed = _Feed();
    conversation = {
      'server_now': _iso(t0),
      'is_buddy': true,
      'conversation_id': conv,
      'buddy_last_read_at': null,
      'blocked_by_me': false,
      'messages': <Map<String, dynamic>>[],
    };
    server.routes['get_chat_messages'] = (_) => conversation;
    server.routes['mark_read'] = (_) => _iso(t0);
    server.routes['send_chat_message'] = (p) => {
          'ok': true,
          'duplicate': false,
          'server_now': _iso(t0),
          'message': _msg(p['p_id'] as String, t0, from: me, to: buddy, body: (p['p_body'] as String).trim()),
        };
    svc = make();
  });

  Future<void> settle([int ms = 0]) async {
    if (ms > 0) await Future<void>.delayed(Duration(milliseconds: ms));
    await pumpEventQueue();
  }

  Future<ChatThread> opened() async {
    final t = svc.open(buddy);
    await settle();
    return t;
  }

  group('limit (D21)', () {
    test('counts like the server: 500 is fine, 501 is refused, blank is empty', () {
      expect(chatTextCheck('a' * 500), ChatSendCheck.ok);
      expect(chatTextCheck('a' * 501), ChatSendCheck.tooLong);
      expect(chatTextCheck(' \n\t '), ChatSendCheck.empty);
      expect(chatTextCheck('  ${'a' * 500}\n'), ChatSendCheck.ok, reason: 'edges the server strips do not count');
      expect(chatLength('😀' * 500), 500, reason: 'code points, like char_length');
    });

    test('an over-long text adds nothing and calls nothing; ok text goes as typed', () async {
      final t = await opened();
      expect(t.send('a' * 501), ChatSendCheck.tooLong);
      expect(t.messages, isEmpty);
      expect(server.to('send_chat_message'), isEmpty);

      expect(t.send('  hello \n'), ChatSendCheck.ok);
      await settle();
      expect(server.params(server.to('send_chat_message').single)['p_body'], '  hello \n');
      expect(t.messages.single.body, 'hello', reason: 'the stored body is what the server returned');
    });
  });

  group('send', () {
    test('a refusal retrying cannot fix is not retryable; a server error is', () async {
      final t = await opened();
      for (final reason in ['empty', 'too_long', 'id_taken']) {
        server.routes['send_chat_message'] = (_) => {'ok': false, 'reason': reason, 'server_now': _iso(t0)};
        t.send('x');
        await settle();
        expect((t.messages.last.delivery, t.messages.last.retryable), (ChatDelivery.failed, false), reason: reason);
      }
      server.routes['send_chat_message'] = (_) => const _Err(500, 'boom');
      t.send('x');
      await settle();
      expect((t.messages.last.delivery, t.messages.last.retryable), (ChatDelivery.failed, true));
    });

    test('session: one shared instance until it is reset', () {
      ChatService.session = svc;
      expect(ChatService.session, same(svc));
      expect(ChatService.session.open(buddy), same(svc.open(buddy)), reason: 'one thread for the pair');
      ChatService.session = null;
      ChatService.session = make();
      expect(ChatService.session, isNot(same(svc)));
      ChatService.session = null;
    });

    test('starts as sending and becomes sent with the server time and deletes-at', () async {
      final t = await opened();
      t.send('on my way');
      expect(t.messages.single.delivery, ChatDelivery.sending);
      await settle();
      final m = t.messages.single;
      expect(m.delivery, ChatDelivery.sent);
      expect(m.createdAt, t0);
      expect(m.deletesAt, t0.add(chatLifetime));
      final p = server.params(server.to('send_chat_message').single);
      expect(p['p_recipient_id'], buddy);
      expect(p['p_id'], m.id);
    });

    test('a server error fails it; a manual retry reuses the id and sends', () async {
      final t = await opened();
      final ok = server.routes['send_chat_message']!;
      server.routes['send_chat_message'] = (_) => const _Err(500, 'boom');
      t.send('x');
      await settle();
      final id = t.messages.single.id;
      expect(t.messages.single.delivery, ChatDelivery.failed);
      expect(server.to('send_chat_message'), hasLength(1), reason: 'no auto-retry on a server error');

      server.routes['send_chat_message'] = ok;
      expect(t.retry(id), isTrue);
      await settle();
      expect(t.messages.single.delivery, ChatDelivery.sent);
      expect(server.to('send_chat_message').map((r) => server.params(r)['p_id']), [id, id]);
    });

    test('offline: keeps sending, retries with the same id, and is sent once back', () async {
      final t = await opened();
      server.down = true;
      t.send('x');
      await settle(80);
      expect(t.messages.single.delivery, ChatDelivery.sending);
      final tries = server.to('send_chat_message').length;
      expect(tries, greaterThan(1));
      server.down = false;
      await settle(200);
      expect(t.messages.single.delivery, ChatDelivery.sent);
      expect(server.to('send_chat_message').map((r) => server.params(r)['p_id']).toSet(), {t.messages.single.id});
    });

    test('offline: a realtime rejoin retries at once', () async {
      svc = make(firstRetry: const Duration(seconds: 10)); // only the rejoin can deliver it
      final t = await opened();
      server.down = true;
      t.send('x');
      await settle();
      server.down = false;
      feed.subscribed!();
      await settle();
      expect(t.messages.single.delivery, ChatDelivery.sent);
    });

    test('offline: fails after the window, backoff capped, then stops; manual retry works', () async {
      final t = await opened();
      server.down = true;
      t.send('x');
      await settle(400);
      expect(t.messages.single.delivery, ChatDelivery.failed);
      final n = server.to('send_chat_message').length;
      // 20, 40, 80, 160, 160 ms inside 300 ms: no tight loop.
      expect(n, inInclusiveRange(3, 6));
      await settle(300);
      expect(server.to('send_chat_message').length, n, reason: 'no retries once failed');

      server.down = false;
      expect(t.retry(t.messages.single.id), isTrue);
      await settle();
      expect(t.messages.single.delivery, ChatDelivery.sent);
    });
  });

  group('rate limit (D45)', () {
    test('exposes until when, greys every thread, and never auto-retries', () async {
      final t = await opened();
      server.routes['send_chat_message'] =
          (_) => {'ok': false, 'reason': 'rate_limited', 'retry_after_seconds': 42, 'server_now': _iso(t0)};
      t.send('x');
      await settle();
      expect(t.messages.single.delivery, ChatDelivery.failed);
      expect(t.rateLimitedUntil, t0.add(const Duration(seconds: 42)));
      expect(svc.rateLimitedUntil, t0.add(const Duration(seconds: 42)));
      expect(t.send('y'), ChatSendCheck.rateLimited);
      expect(t.retry(t.messages.single.id), isFalse);
      await settle(100);
      expect(server.to('send_chat_message'), hasLength(1));
      expect(t.messages, hasLength(1));
    });

    test('a message waiting to retry is failed, not sent, once another send hits the limit', () async {
      svc = make(firstRetry: const Duration(seconds: 10));
      final a = await opened();
      server.down = true;
      a.send('x');
      await settle();
      server.down = false;
      server.routes['send_chat_message'] =
          (_) => {'ok': false, 'reason': 'rate_limited', 'retry_after_seconds': 42, 'server_now': _iso(t0)};
      final b = svc.open('55555555-5555-4555-8555-555555555555');
      await settle();
      b.send('y');
      await settle();
      expect(svc.rateLimitedUntil, isNotNull);
      final n = server.to('send_chat_message').length;
      feed.subs.first(); // a's rejoin
      await settle();
      expect(server.to('send_chat_message'), hasLength(n));
      expect(a.messages.single.delivery, ChatDelivery.failed);
    });
  });

  group('load', () {
    test('expired messages are not shown (server clock), deletes-at is exposed', () async {
      // The phone is 5 hours fast; the server clock decides.
      svc = ChatService(
          client: server.client, userId: me, join: feed.call, clock: ServerClock(() => t0.add(const Duration(hours: 5))));
      conversation['messages'] = [
        _msg('old', t0.subtract(const Duration(hours: 24))),
        _msg('new', t0.subtract(const Duration(hours: 23))),
      ];
      final t = await opened();
      expect(t.messages.map((m) => m.id), ['new']);
      expect(t.messages.single.deletesAt, t0.add(const Duration(hours: 1)));
      expect(t.status, ChatThreadStatus.open);
    });

    test('a failed first load says so, and reload recovers', () async {
      server.down = true;
      final t = await opened();
      expect(t.status, ChatThreadStatus.loadFailed);
      server.down = false;
      await t.reload();
      expect(t.status, ChatThreadStatus.open);
    });
  });

  group('read state (D29, D32)', () {
    test('seen is created_at <= buddy last_read_at, for my sent messages only', () async {
      conversation['messages'] = [
        _msg('a', t0.subtract(const Duration(minutes: 3)), from: me, to: buddy),
        _msg('b', t0.subtract(const Duration(minutes: 2)), from: buddy, to: me),
        _msg('c', t0.subtract(const Duration(minutes: 1)), from: me, to: buddy),
      ];
      conversation['buddy_last_read_at'] = _iso(t0.subtract(const Duration(minutes: 2)));
      final t = await opened();
      final byId = {for (final m in t.messages) m.id: m};
      expect(t.seen(byId['a']!), isTrue);
      expect(t.seen(byId['b']!), isFalse);
      expect(t.seen(byId['c']!), isFalse);

      // A read broadcast reloads; an older answer never moves it back.
      conversation['buddy_last_read_at'] = _iso(t0);
      feed.event!();
      await settle();
      expect(t.seen(byId['c']!), isTrue);
      conversation['buddy_last_read_at'] = _iso(t0.subtract(const Duration(hours: 1)));
      feed.event!();
      await settle();
      expect(t.buddyLastReadAt, t0);
    });

    test('mark_read on open and on a new buddy message, not on my own read echo', () async {
      conversation['messages'] = [_msg('b1', t0.subtract(const Duration(minutes: 1)))];
      await opened();
      expect(server.to('mark_read').map(server.params), [
        {'p_conversation_id': conv}
      ]);
      feed.event!(); // my own read broadcast
      await settle();
      expect(server.to('mark_read'), hasLength(1));
      conversation['messages'] = [...conversation['messages'] as List, _msg('b2', t0)];
      feed.event!();
      await settle();
      expect(server.to('mark_read'), hasLength(2));
    });

    test('no buddy message, no mark_read', () async {
      await opened();
      expect(server.to('mark_read'), isEmpty);
    });

    test('paused: a new buddy message is not marked read, sends go on; resume marks it', () async {
      final t = await opened();
      t.pause();
      conversation['messages'] = [_msg('b1', t0)];
      feed.event!();
      t.send('from the lock screen');
      await settle();
      expect(t.messages.map((m) => m.id), contains('b1'));
      expect(server.to('mark_read'), isEmpty, reason: 'nothing is read in the background');
      expect(t.messages.last.delivery, ChatDelivery.sent);

      t.resume();
      await settle();
      expect(server.to('mark_read'), hasLength(1));
      t.resume(); // not paused: nothing more
      await settle();
      expect(server.to('get_chat_messages'), hasLength(3));
    });

    test('unread per buddy, from reads and received rows, without the body or mark_read', () async {
      expect(
          unreadBuddyIds([
            {'friendship_id': 'f1', 'sender_id': 'b1', 'created_at': _iso(t0)},
            {'friendship_id': 'f2', 'sender_id': 'b2', 'created_at': _iso(t0)},
            {'friendship_id': 'f3', 'sender_id': 'b3', 'created_at': _iso(t0)},
          ], [
            {'friendship_id': 'f1', 'last_read_at': _iso(t0)},
            {'friendship_id': 'f2', 'last_read_at': _iso(t0.subtract(const Duration(seconds: 1)))},
          ]),
          {'b2', 'b3'});

      server.routes['chat_reads'] = (_) => [];
      server.routes['chat_messages'] = (_) => [
            {'friendship_id': conv, 'sender_id': buddy, 'created_at': _iso(t0)}
          ];
      expect(await svc.loadUnreadBuddyIds(), {buddy});
      final select = server.to('chat_messages').single.url.queryParameters['select']!;
      expect(select.contains('body'), isFalse);
      expect(server.to('mark_read'), isEmpty);
    });
  });

  group('realtime channel', () {
    test('one private topic per conversation, joined on open and left on close', () async {
      final t = await opened();
      expect(feed.topics, ['chat:$conv']);
      final again = svc.open(buddy);
      expect(identical(again, t), isTrue);
      await settle();
      expect(feed.topics, hasLength(1), reason: 'opening twice shares the channel');
      again.close();
      expect(feed.open, 1);
      t.close();
      t.close();
      expect(feed.open, 0);
      expect(feed.left, 1);
    });

    test('closed before the first load returns: never joins', () async {
      final t = svc.open(buddy);
      t.close();
      await settle();
      expect(feed.topics, isEmpty);
    });

    test('a message broadcast is a poke: the data comes from get_chat_messages', () async {
      final t = await opened();
      conversation['messages'] = [_msg('b1', t0)];
      feed.event!();
      await settle();
      expect(t.messages.single.body, 'hi');
      expect(server.to('get_chat_messages').length, greaterThanOrEqualTo(2));
    });
  });

  group('ended (D46)', () {
    test('a load that says not buddies ends the thread and never joins', () async {
      conversation['is_buddy'] = false;
      conversation['conversation_id'] = null;
      final t = await opened();
      expect(t.status, ChatThreadStatus.ended);
      expect(feed.topics, isEmpty);
      expect(t.send('x'), ChatSendCheck.ended);
    });

    test('a reload that finds the pair gone ends it and keeps what was shown (reportable)', () async {
      conversation['messages'] = [_msg('b1', t0)];
      final t = await opened();
      conversation['is_buddy'] = false;
      conversation['conversation_id'] = null;
      conversation['messages'] = <Map<String, dynamic>>[];
      feed.event!();
      await settle();
      expect(t.status, ChatThreadStatus.ended);
      expect(t.messages.map((m) => m.id), ['b1']);
      expect(feed.open, 0);
    });

    test('a send refused as not buddies ends it and leaves the channel', () async {
      final t = await opened();
      server.routes['send_chat_message'] = (_) => {'ok': false, 'reason': 'not_buddies', 'server_now': _iso(t0)};
      t.send('x');
      await settle();
      expect(t.status, ChatThreadStatus.ended);
      expect(t.messages.single.delivery, ChatDelivery.failed);
      expect(feed.open, 0);
      expect(t.retry(t.messages.single.id), isFalse);
    });

    test('mark_read refused as not_a_member ends it', () async {
      conversation['messages'] = [_msg('b1', t0)];
      server.routes['mark_read'] = (_) => const _Err(400, 'not_a_member');
      final t = await opened();
      await settle();
      expect(t.status, ChatThreadStatus.ended);
    });
  });

  group('safety', () {
    test('mute, unmute, block, unblock call the v1 functions; never set_chat_block', () async {
      for (final fn in ['set_chat_mute', 'clear_chat_mute', 'block_buddy', 'unblock_user']) {
        server.routes[fn] = (_) => fn.endsWith('mute') ? null : true;
      }
      final t = await opened();
      expect(await svc.mute(buddy, ChatMuteFor.eightHours), isTrue);
      expect(await svc.mute(buddy, ChatMuteFor.oneWeek), isTrue);
      expect(await svc.mute(buddy, ChatMuteFor.untilOff), isTrue);
      expect(server.to('set_chat_mute').map((r) => server.params(r)['p_until']),
          [_iso(t0.add(const Duration(hours: 8))), _iso(t0.add(const Duration(days: 7))), null]);
      expect(await svc.unmute(buddy), isTrue);
      expect(server.params(server.to('clear_chat_mute').single), {'p_buddy_id': buddy});

      expect(await svc.block(buddy), isTrue);
      expect(server.params(server.to('block_buddy').single), {'p_user_id': buddy});
      expect(t.status, ChatThreadStatus.ended, reason: 'block removes the buddy (D40)');
      expect(await svc.unblock(buddy), isTrue);
      expect(server.params(server.to('unblock_user').single), {'p_user_id': buddy});
      expect(server.to('set_chat_block'), isEmpty);
    });

    test('failures answer false, not a throw', () async {
      server.routes['block_buddy'] = (_) => const _Err(400, 'invalid_user');
      expect(await svc.block(buddy), isFalse);
      server.down = true;
      expect(await svc.mute(buddy, ChatMuteFor.untilOff), isFalse);
      expect(await svc.unblock(buddy), isFalse);
    });

    test('a failure logs the function and the error code, never ids or the server text', () async {
      final out = <String>[];
      Future<bool> logged(Future<bool> Function() call) =>
          runZoned(call, zoneSpecification: ZoneSpecification(print: (_, _, _, line) => out.add(line)));
      server.routes['block_buddy'] = (_) => const _Err(409, 'Key (id)=(x) of Sam sam@example.com', '23503');
      expect(await logged(() => svc.block(buddy)), isFalse);
      server.down = true;
      expect(await logged(() => svc.unmute(buddy)), isFalse);
      expect(out, ['[DEBUG] chat block_buddy failed: 23503', startsWith('[DEBUG] chat clear_chat_mute failed: ')]);
      for (final private in ['Sam', 'example.com', buddy, 'Key']) {
        expect(out.join(), isNot(contains(private)));
      }
    });

    test('loadMutes: running mutes only, null until turned off; it throws on failure', () async {
      server.routes['chat_mutes'] = (_) => [
            {'buddy_id': 'on', 'muted_until': _iso(t0.add(const Duration(hours: 1)))},
            {'buddy_id': 'over', 'muted_until': _iso(t0)},
            {'buddy_id': 'always', 'muted_until': null},
          ];
      expect(await svc.loadMutes(), {'on': t0.add(const Duration(hours: 1)), 'always': null});
      expect(server.to('chat_mutes').single.url.queryParameters, {'select': 'buddy_id,muted_until'});
      server.down = true;
      await expectLater(svc.loadMutes(), throwsA(anything));
    });

    test('loadBlocked: the blocked ids with the public profile fields; nobody blocked reads no profile', () async {
      server.routes['chat_blocks'] = (_) => [];
      expect(await svc.loadBlocked(), isEmpty);
      expect(server.to('user_profiles'), isEmpty);
      server.routes['chat_blocks'] = (_) => [
            {'blocked_id': buddy},
          ];
      server.routes['user_profiles'] = (_) => [
            {'id': buddy, 'display_name': 'Sam', 'avatar_id': null},
          ];
      expect((await svc.loadBlocked()).single['display_name'], 'Sam');
      final q = server.to('user_profiles').single.url.queryParameters;
      expect(q['select'], 'id,display_name,avatar_id');
      expect(q['id'], contains(buddy));
    });

    test('report maps each answer', () async {
      for (final (reply, want) in [
        ({'ok': true, 'duplicate': false}, ChatReportStatus.reported),
        ({'ok': true, 'duplicate': true}, ChatReportStatus.alreadyReported),
        ({'ok': false, 'reason': 'message_not_found'}, ChatReportStatus.messageGone),
        ({'ok': false, 'reason': 'rate_limited'}, ChatReportStatus.rateLimited),
        ({'ok': false, 'reason': 'invalid_reason'}, ChatReportStatus.error),
      ]) {
        server.routes['report_chat_message'] = (_) => reply;
        expect(await svc.report(messageId: 'm', reason: ChatReportReason.spam), want);
      }
      expect(server.params(server.to('report_chat_message').first),
          {'p_message_id': 'm', 'p_reason': 'spam', 'p_note': null});
      server.down = true;
      expect(await svc.report(messageId: 'm', reason: ChatReportReason.spam), ChatReportStatus.offline);
    });
  });

  test('privacy: no message text in logs, through every path', () async {
    const secret = 'my-secret-message-text';
    final out = <String>[];
    final oldDebugPrint = debugPrint;
    debugPrint = (String? m, {int? wrapWidth}) => out.add(m ?? '');
    try {
      await runZoned(() async {
        conversation['messages'] = [_msg('b1', t0, body: secret)];
        final t = await opened();
        t.send(secret); // sent
        await settle();
        server.routes['send_chat_message'] = (_) => const _Err(500, 'boom');
        t.send(secret); // failed
        await settle();
        server.down = true;
        t.send(secret); // offline, then failed
        await settle(400);
        server.down = false;
        server.routes['send_chat_message'] = (_) => {'ok': false, 'reason': 'not_buddies'};
        t.retry(t.messages.last.id); // ended
        await settle();
        await svc.report(messageId: 'b1', reason: ChatReportReason.other);
        expect(t.messages.map((m) => m.toString()).any((s) => s.contains(secret)), isFalse);
        t.close();
      }, zoneSpecification: ZoneSpecification(print: (_, _, _, line) => out.add(line)));
    } finally {
      debugPrint = oldDebugPrint;
    }
    expect(out.where((l) => l.contains(secret)), isEmpty);
    expect(out, isEmpty, reason: 'the chat service prints nothing at all');
  });
}
