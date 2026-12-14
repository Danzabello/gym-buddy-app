import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../utils/crash_report.dart';
import '../utils/debug_logger.dart';
import '../utils/network_error.dart';
import 'handshake_service.dart' show ServerClock;

/// 24-hour buddy chat, service layer only. Server: migration
/// 20261208230000_chat_v1.sql; design: dev/chat/design.md (P7 note wins).
/// Messages live in memory only. Nothing here logs, prints or reports a
/// message body anywhere (privacy): keep it that way.

/// The server's cap (D21), in code points like Postgres char_length.
const int chatMaxLength = 500;
const Duration chatLifetime = Duration(hours: 24);

/// What the server strips from both ends (btrim with ' \t\n\r'). Used only to
/// count the way the server counts; the text is sent exactly as typed.
final _edges = RegExp(r'^[ \t\n\r]+|[ \t\n\r]+$');

/// The length the server will count for [text], for a counter in the UI.
int chatLength(String text) => text.replaceAll(_edges, '').runes.length;

enum ChatDelivery { sending, sent, failed }

class ChatMessage {
  final String id;
  final String senderId;
  final String recipientId;
  final String body;

  /// Server clock (a local guess while still sending).
  final DateTime createdAt;

  /// When the server deletes it (D34).
  final DateTime deletesAt;
  ChatDelivery delivery;

  /// False once the server refused it for good (empty, too_long, id_taken):
  /// sending the same id again cannot help, so the screen offers no retry.
  bool retryable = true;

  ChatMessage({
    required this.id,
    required this.senderId,
    required this.recipientId,
    required this.body,
    required this.createdAt,
    required this.deletesAt,
    this.delivery = ChatDelivery.sent,
  });

  factory ChatMessage.fromMap(Map<String, dynamic> m) {
    final created = DateTime.parse(m['created_at'] as String);
    final expires = m['expires_at'] as String?;
    return ChatMessage(
      id: m['id'] as String,
      senderId: m['sender_id'] as String,
      recipientId: m['recipient_id'] as String,
      body: m['body'] as String,
      createdAt: created,
      deletesAt: expires == null ? created.add(chatLifetime) : DateTime.parse(expires),
    );
  }

  /// Oldest first, the id breaking ties, the server's order.
  static int byTime(ChatMessage a, ChatMessage b) {
    final t = a.createdAt.compareTo(b.createdAt);
    return t != 0 ? t : a.id.compareTo(b.id);
  }
}

/// Answer to [ChatThread.send] / [chatTextCheck]. Only [ok] adds a message.
enum ChatSendCheck { ok, empty, tooLong, rateLimited, ended }

/// Whether [text] can be sent at all: never trimmed or cut to fit.
ChatSendCheck chatTextCheck(String text) {
  final n = chatLength(text);
  if (n == 0) return ChatSendCheck.empty;
  return n > chatMaxLength ? ChatSendCheck.tooLong : ChatSendCheck.ok;
}

enum ChatThreadStatus {
  loading,

  /// The first load failed; [ChatThread.reload] tries again.
  loadFailed,
  open,

  /// D46: the pair no longer exists (removed or blocked). Read-only; show
  /// the ended state, not an error.
  ended,
}

enum ChatMuteFor { eightHours, oneWeek, untilOff }

/// The reasons the server accepts, by [name].
enum ChatReportReason { harassment, spam, sexual, hate, threat, other }

enum ChatReportStatus { reported, alreadyReported, messageGone, rateLimited, offline, error }

ChatReportStatus chatReportStatusFromJson(Map<String, dynamic> j) {
  if (j['ok'] == true) {
    return j['duplicate'] == true ? ChatReportStatus.alreadyReported : ChatReportStatus.reported;
  }
  return switch (j['reason']) {
    'message_not_found' => ChatReportStatus.messageGone,
    'rate_limited' => ChatReportStatus.rateLimited,
    _ => ChatReportStatus.error,
  };
}

/// Buddies with a message newer than my last read of that conversation, from
/// chat_messages rows (friendship_id, sender_id, created_at) addressed to me
/// and my chat_reads rows (friendship_id, last_read_at).
Set<String> unreadBuddyIds(List<Map<String, dynamic>> received, List<Map<String, dynamic>> myReads) {
  final readAt = {
    for (final r in myReads) r['friendship_id'] as String: DateTime.parse(r['last_read_at'] as String)
  };
  return {
    for (final m in received)
      if (readAt[m['friendship_id']] == null ||
          DateTime.parse(m['created_at'] as String).isAfter(readAt[m['friendship_id']]!))
        m['sender_id'] as String
  };
}

/// D39: some buddy has an unread message (the Buddies nav dot). Whoever loads
/// unread ids last sets it: Home at start and on resume, and the Buddies tab.
final buddiesUnread = ValueNotifier<bool>(false);

typedef ChatLeave = void Function();

/// Joins the private broadcast topic [topic]. [onEvent] on any message or
/// read broadcast (they carry ids and times only), [onSubscribed] on every
/// (re)join, which is also the "connection is back" signal.
typedef ChatJoin = ChatLeave Function(
    String topic, void Function() onEvent, void Function() onSubscribed);

class ChatService {
  /// One instance per signed-in session: use [session].
  ChatService({
    SupabaseClient? client,
    String? userId,
    ChatJoin? join,
    ServerClock? clock,
    this.resyncEvery = const Duration(seconds: 60),
    this.retryWindow = const Duration(seconds: 60),
    this.firstRetry = const Duration(seconds: 2),
  })  : _client = client ?? Supabase.instance.client,
        _userId = userId,
        _clock = clock ?? ServerClock() {
    _join = join ?? _realtimeJoin;
  }

  final SupabaseClient _client;
  final String? _userId;
  final ServerClock _clock;
  late final ChatJoin _join;

  /// An open thread reloads this often: buddy removal broadcasts nothing.
  final Duration resyncEvery;

  /// D44: how long a message keeps retrying by itself before it is failed.
  final Duration retryWindow;

  /// First automatic retry delay; it doubles, capped at 8 times this.
  final Duration firstRetry;

  String get _uid => _userId ?? _client.auth.currentUser?.id ?? '';

  static ChatService? _session;

  /// The instance the Buddies page, Home and every thread share, so they share
  /// the rate limit and the open threads. Made on first use (never with the
  /// chat flag off); Home sets it to null when it goes away (sign-out).
  static ChatService get session => _session ??= ChatService();
  static set session(ChatService? s) => _session = s;

  DateTime serverNow() => _clock.now();

  /// A random UUID v4, made once per message and reused for every retry.
  static String newMessageId([Random? random]) {
    final r = random ?? Random.secure();
    final b = List<int>.generate(16, (_) => r.nextInt(256));
    b[6] = (b[6] & 0x0f) | 0x40;
    b[8] = (b[8] & 0x3f) | 0x80;
    final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
        '${h.substring(16, 20)}-${h.substring(20)}';
  }

  // ── Threads ──────────────────────────────────────────────────────────────

  final _threads = <String, ChatThread>{};

  /// The thread with [buddyId]: loads, joins `chat:<conversation id>`, marks
  /// read. Opening it twice returns the same thread (one channel per
  /// conversation); each open needs its own [ChatThread.close].
  ChatThread open(String buddyId) {
    final t = _threads[buddyId];
    if (t != null) {
      t._refs++;
      return t;
    }
    return _threads[buddyId] = ChatThread._(this, buddyId).._start();
  }

  // ── Rate limit (D45), per sender over all buddies ────────────────────────

  DateTime? _limitedUntil;
  Timer? _limitTimer;

  /// Server time until which Send should be greyed; null when free.
  DateTime? get rateLimitedUntil {
    final u = _limitedUntil;
    return u != null && u.isAfter(serverNow()) ? u : null;
  }

  void _rateLimit(Duration wait) {
    _limitedUntil = serverNow().add(wait);
    _limitTimer?.cancel();
    _limitTimer = Timer(wait, _notifyAll);
    _notifyAll();
  }

  void _notifyAll() {
    for (final t in [..._threads.values]) {
      t._notify();
    }
  }

  // ── List and safety ──────────────────────────────────────────────────────

  /// D32: buddy ids with an unread message. Reads only, never mark_read.
  // ponytail: reads every unexpired received row (no body); an RPC if that grows.
  /// Also sets [buddiesUnread].
  Future<Set<String>> loadUnreadBuddyIds() async {
    final reads = await _client.from('chat_reads').select('friendship_id, last_read_at').eq('user_id', _uid);
    final received =
        await _client.from('chat_messages').select('friendship_id, sender_id, created_at').eq('recipient_id', _uid);
    final ids = unreadBuddyIds(received, reads);
    buddiesUnread.value = ids.isNotEmpty;
    return ids;
  }

  /// Newest message time per conversation (friendship id), whoever sent it.
  /// RLS returns only unexpired rows, so a conversation missing here had no
  /// message in the last 24 hours. Ids and times only, never a body.
  // ponytail: reads every unexpired row of mine; an RPC if that grows.
  Future<Map<String, DateTime>> loadNewestMessageTimes() async {
    final rows =
        await _client.from('chat_messages').select('friendship_id, created_at').order('created_at', ascending: false);
    final newest = <String, DateTime>{};
    for (final r in rows) {
      final id = r['friendship_id'] as String?;
      if (id != null) newest.putIfAbsent(id, () => DateTime.parse(r['created_at'] as String));
    }
    return newest;
  }

  /// D42: silences chat push from [buddyId]. False when it failed.
  Future<bool> mute(String buddyId, ChatMuteFor howLong) {
    final until = switch (howLong) {
      ChatMuteFor.eightHours => serverNow().add(const Duration(hours: 8)),
      ChatMuteFor.oneWeek => serverNow().add(const Duration(days: 7)),
      ChatMuteFor.untilOff => null,
    };
    return _ok('set_chat_mute', {'p_buddy_id': buddyId, 'p_until': until?.toUtc().toIso8601String()});
  }

  Future<bool> unmute(String buddyId) => _ok('clear_chat_mute', {'p_buddy_id': buddyId});

  /// My mutes still running: buddy id to the end time (null: until turned
  /// off). RLS returns only my rows; one can outlive the buddy. Throws on
  /// failure.
  Future<Map<String, DateTime?>> loadMutes() async {
    final rows = await _client.from('chat_mutes').select('buddy_id, muted_until');
    final now = serverNow();
    final mutes = {
      for (final r in rows) r['buddy_id'] as String: DateTime.tryParse(r['muted_until'] as String? ?? '')
    };
    return mutes..removeWhere((_, until) => until != null && !until.isAfter(now));
  }

  /// D40: blocks [userId] and removes the buddy (and the shared streak) in
  /// one go. An open thread with them ends. False when it failed.
  Future<bool> block(String userId) async {
    final ok = await _ok('block_buddy', {'p_user_id': userId});
    if (ok) _threads[userId]?._end();
    return ok;
  }

  /// Deletes the block only; the buddy does not come back. True when a block
  /// was removed.
  Future<bool> unblock(String userId) async {
    try {
      return await _client.rpc('unblock_user', params: {'p_user_id': userId}) == true;
    } catch (_) {
      return false;
    }
  }

  /// The ids the signed-in user has blocked. Throws on failure.
  Future<Set<String>> loadBlockedIds() async {
    final rows = await _client.from('chat_blocks').select('blocked_id');
    return {for (final r in rows) r['blocked_id'] as String};
  }

  /// The people the signed-in user has blocked, with the profile fields any
  /// signed-in user may read. Throws on failure.
  Future<List<Map<String, dynamic>>> loadBlocked() async {
    final ids = await loadBlockedIds();
    if (ids.isEmpty) return [];
    return _client.from('user_profiles').select('id, display_name, avatar_id').inFilter('id', ids.toList());
  }

  /// Reports a received message. The server copies it; no text leaves here.
  Future<ChatReportStatus> report({
    required String messageId,
    required ChatReportReason reason,
    String? note,
  }) async {
    try {
      final j = Map<String, dynamic>.from(await _client.rpc('report_chat_message',
          params: {'p_message_id': messageId, 'p_reason': reason.name, 'p_note': note}) as Map);
      return chatReportStatusFromJson(j);
    } catch (e) {
      return isNetworkError(e) ? ChatReportStatus.offline : ChatReportStatus.error;
    }
  }

  Future<bool> _ok(String fn, Map<String, dynamic> params) async {
    try {
      await _client.rpc(fn, params: params);
      return true;
    } catch (e, st) {
      // The function and the error code only: a message or details can carry row values.
      debugLog('chat $fn failed: ${e is PostgrestException ? e.code : e.runtimeType}');
      reportNonFatal(e, st, 'chat $fn');
      return false;
    }
  }

  void _syncClock(Map<String, dynamic> j) {
    final now = DateTime.tryParse(j['server_now'] as String? ?? '');
    if (now != null) _clock.sync(now);
  }

  ChatLeave _realtimeJoin(String topic, void Function() onEvent, void Function() onSubscribed) {
    final ch = _client
        .channel(topic, opts: const RealtimeChannelConfig(private: true))
        .onBroadcast(event: 'message', callback: (_) => onEvent())
        .onBroadcast(event: 'read', callback: (_) => onEvent())
        .subscribe((status, _) {
      if (status == RealtimeSubscribeStatus.subscribed) onSubscribed();
    });
    return () => _client.removeChannel(ch);
  }
}

class _Pending {
  int attempts = 0;
  bool inFlight = false;
  Timer? retry, deadline;

  void cancel() {
    retry?.cancel();
    deadline?.cancel();
  }
}

/// One open conversation. Listen for changes; call [close] when the screen
/// goes away. On app pause call [pause], not [close]: sending and failed
/// messages stay, and nothing is marked read in the background.
class ChatThread extends ChangeNotifier {
  ChatThread._(this._svc, this.buddyId);

  final ChatService _svc;
  final String buddyId;
  int _refs = 1;
  bool _closed = false;

  ChatThreadStatus status = ChatThreadStatus.loading;

  /// Oldest first: confirmed messages, then this phone's sending/failed ones.
  List<ChatMessage> messages = [];

  /// The friendship id; the realtime topic is `chat:<this>`.
  String? conversationId;

  /// When the buddy last read this conversation (never moves back).
  DateTime? buddyLastReadAt;

  /// Answered loads so far (open, the 60 s resync, a broadcast, resume): the
  /// screen reloads its cards when this moves.
  int loads = 0;

  DateTime? get rateLimitedUntil => _svc.rateLimitedUntil;

  /// The server's clock, which the message times and the rate limit use.
  DateTime serverNow() => _svc.serverNow();

  /// D29: my sent message the buddy has seen.
  bool seen(ChatMessage m) =>
      m.senderId != buddyId &&
      m.delivery == ChatDelivery.sent &&
      buddyLastReadAt != null &&
      !m.createdAt.isAfter(buddyLastReadAt!);

  final _pending = <String, _Pending>{};
  ChatLeave? _leave;
  Timer? _resync;
  DateTime? _markedUpTo;
  bool _reloading = false, _again = false;
  bool _paused = false;

  /// The app went to the background: mark-read waits; sends and retries go on.
  void pause() => _paused = true;

  /// Back on screen: reloads, which marks read what is now shown.
  void resume() {
    if (!_paused) return;
    _paused = false;
    reload();
  }

  void _start() {
    _resync = Timer.periodic(_svc.resyncEvery, (_) => reload());
    reload();
  }

  void close() {
    if (_closed || --_refs > 0) return;
    _closed = true;
    _svc._threads.remove(buddyId);
    _stop();
    // A message still in flight finishes on the server or not; it is not
    // retried once nobody is looking.
  }

  void _stop() {
    _resync?.cancel();
    for (final p in _pending.values) {
      p.cancel();
    }
    _leave?.call();
    _leave = null;
  }

  void _notify() {
    if (!_closed) notifyListeners();
  }

  void _end() {
    if (_closed) return;
    status = ChatThreadStatus.ended;
    for (final m in messages) {
      if (m.delivery == ChatDelivery.sending) m.delivery = ChatDelivery.failed;
    }
    _stop();
    _pending.clear();
    _notify();
  }

  // ── Load ─────────────────────────────────────────────────────────────────

  /// Reloads from get_chat_messages: at most one in flight plus one queued.
  Future<void> reload() async {
    if (_reloading) {
      _again = true;
      return;
    }
    _reloading = true;
    try {
      do {
        _again = false;
        await _load();
      } while (_again && !_closed && status != ChatThreadStatus.ended);
    } finally {
      _reloading = false;
    }
  }

  Future<void> _load() async {
    if (_closed || status == ChatThreadStatus.ended) return;
    final Map<String, dynamic> j;
    try {
      j = Map<String, dynamic>.from(
          await _svc._client.rpc('get_chat_messages', params: {'p_buddy_id': buddyId}) as Map);
    } catch (_) {
      if (status == ChatThreadStatus.loading) status = ChatThreadStatus.loadFailed;
      _notify();
      return;
    }
    if (_closed || status == ChatThreadStatus.ended) return;
    loads++;
    _svc._syncClock(j);
    final asOf = DateTime.parse(j['server_now'] as String);
    final read = DateTime.tryParse(j['buddy_last_read_at'] as String? ?? '');
    if (read != null && (buddyLastReadAt == null || read.isAfter(buddyLastReadAt!))) buddyLastReadAt = read;
    // Gone: the server now hides the rows, so keep what is on screen (it can
    // still be reported) instead of taking its empty list.
    if (j['is_buddy'] != true || j['blocked_by_me'] == true) return _end();

    // D33: anything past its 24 hours is simply left out.
    final server = [
      for (final m in (j['messages'] as List? ?? const []))
        ChatMessage.fromMap(Map<String, dynamic>.from(m as Map))
    ].where((m) => m.deletesAt.isAfter(asOf)).toList();
    final ids = {for (final m in server) m.id};
    for (final id in ids) {
      _pending.remove(id)?.cancel(); // stored after all: it is sent
    }
    // Keep this phone's unconfirmed messages, and sent ones newer than this
    // answer (it was read before they were stored).
    final local = messages.where((m) =>
        !ids.contains(m.id) && (m.delivery != ChatDelivery.sent || m.createdAt.isAfter(asOf)));
    messages = [...server..sort(ChatMessage.byTime), ...local];

    status = ChatThreadStatus.open;
    conversationId = j['conversation_id'] as String?;
    if (_leave == null && conversationId != null) {
      _leave = _svc._join('chat:$conversationId', reload, _onSubscribed);
    }
    final newest = server.where((m) => m.senderId == buddyId).map((m) => m.createdAt).fold<DateTime?>(
        null, (a, b) => a == null || b.isAfter(a) ? b : a);
    if (!_paused && newest != null && (_markedUpTo == null || newest.isAfter(_markedUpTo!))) _markRead(newest);
    _notify();
  }

  void _onSubscribed() {
    reload();
    for (final e in _pending.entries.toList()) {
      if (_byId(e.key)?.delivery == ChatDelivery.sending) _attempt(e.key);
    }
  }

  /// D29/D32: only for a buddy message newer than the last one marked, so my
  /// own read broadcast coming back does not call it again.
  Future<void> _markRead(DateTime upTo) async {
    final before = _markedUpTo;
    _markedUpTo = upTo;
    try {
      await _svc._client.rpc('mark_read', params: {'p_conversation_id': conversationId});
    } catch (e) {
      if (e is PostgrestException && e.message.contains('not_a_member')) return _end();
      if (_markedUpTo == upTo) _markedUpTo = before;
    }
  }

  // ── Send ─────────────────────────────────────────────────────────────────

  /// Adds [text] as a sending message and sends it; anything but
  /// [ChatSendCheck.ok] adds nothing, so the text stays in the box.
  ChatSendCheck send(String text) {
    final check = chatTextCheck(text);
    if (check != ChatSendCheck.ok) return check;
    if (status == ChatThreadStatus.ended || _closed) return ChatSendCheck.ended;
    if (rateLimitedUntil != null) return ChatSendCheck.rateLimited;
    final now = _svc.serverNow();
    final m = ChatMessage(
      id: ChatService.newMessageId(),
      senderId: _svc._uid,
      recipientId: buddyId,
      body: text,
      createdAt: now,
      deletesAt: now.add(chatLifetime),
      delivery: ChatDelivery.sending,
    );
    messages = [...messages, m];
    _go(m);
    return check;
  }

  /// Manual retry of a failed message, same id. False when it cannot go now.
  bool retry(String messageId) {
    final m = _byId(messageId);
    if (m == null || m.delivery != ChatDelivery.failed) return false;
    if (status == ChatThreadStatus.ended || _closed || rateLimitedUntil != null) return false;
    m.delivery = ChatDelivery.sending;
    _go(m);
    return true;
  }

  ChatMessage? _byId(String id) {
    for (final m in messages) {
      if (m.id == id) return m;
    }
    return null;
  }

  void _go(ChatMessage m) {
    final p = _pending[m.id] ??= _Pending();
    p.cancel();
    p.attempts = 0;
    p.deadline = Timer(_svc.retryWindow, () {
      p.retry?.cancel();
      if (m.delivery == ChatDelivery.sending) {
        m.delivery = ChatDelivery.failed; // a late success still turns it sent
        _notify();
      }
    });
    _notify();
    _attempt(m.id);
  }

  Future<void> _attempt(String id) async {
    final p = _pending[id];
    final m = _byId(id);
    if (p == null || m == null || p.inFlight) return;
    if (rateLimitedUntil != null) return _fail(m, p); // D45: never retry through it
    p.inFlight = true;
    p.retry?.cancel();
    Map<String, dynamic>? j;
    Object? error;
    try {
      j = Map<String, dynamic>.from(await _svc._client.rpc('send_chat_message',
          params: {'p_id': id, 'p_recipient_id': buddyId, 'p_body': m.body}) as Map);
    } catch (e) {
      error = e;
    }
    p.inFlight = false;
    if (_closed || !identical(_pending[id], p)) return;
    if (j != null) return _settle(m, p, j);
    if (isNetworkError(error!) && m.delivery == ChatDelivery.sending) {
      final cap = _svc.firstRetry * 8;
      final wait = _svc.firstRetry * (1 << min(p.attempts++, 3));
      p.retry = Timer(wait > cap ? cap : wait, () => _attempt(id));
      return;
    }
    _fail(m, p);
  }

  void _settle(ChatMessage m, _Pending p, Map<String, dynamic> j) {
    _svc._syncClock(j);
    if (j['ok'] == true) {
      p.cancel();
      _pending.remove(m.id);
      final stored = ChatMessage.fromMap(Map<String, dynamic>.from(j['message'] as Map));
      messages = [for (final x in messages) x.id == m.id ? stored : x];
      return _notify();
    }
    switch (j['reason']) {
      case 'not_buddies' || 'blocked':
        m.delivery = ChatDelivery.failed;
        return _end();
      case 'rate_limited':
        _fail(m, p);
        _svc._rateLimit(Duration(seconds: (j['retry_after_seconds'] as num?)?.toInt() ?? 60));
      default: // empty, too_long, id_taken: retrying the same id cannot help
        m.retryable = false;
        _fail(m, p);
    }
  }

  void _fail(ChatMessage m, _Pending p) {
    p.cancel();
    m.delivery = ChatDelivery.failed;
    _notify();
  }
}
