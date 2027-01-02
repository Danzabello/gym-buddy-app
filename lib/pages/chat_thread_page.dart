import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:intl/intl.dart' show DateFormat;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import '../home/scene_colors.dart';
import '../services/chat_cards.dart';
import '../services/chat_service.dart';
import '../services/handshake_service.dart';
import '../services/tab_refresh.dart' show profileZone;
import '../theme/app_theme.dart';
import '../utils/run_once.dart';
import '../widgets/buddy_actions.dart';
import '../widgets/buddy_chat_row.dart' show pairRingLabel;
import '../widgets/chat_options.dart';
import '../widgets/midnight_background.dart';
import '../widgets/midnight_dialog.dart';
import '../widgets/pair_ring.dart';
import '../widgets/profile_view_dialog.dart';
import '../widgets/schedule_workout_sheet.dart';
import '../widgets/status_toast.dart';

/// D19: a new group after this long a gap.
const chatGroupGap = Duration(minutes: 15);

/// D21: the counter shows from this many characters.
const chatCounterFrom = 450;

/// What the thread shows, oldest first.
sealed class ChatEntry {}

class ChatDayLabel extends ChatEntry {
  ChatDayLabel(this.text);
  final String text;
}

class ChatBubbleEntry extends ChatEntry {
  ChatBubbleEntry(this.message, {required this.mine});
  final ChatMessage message;
  final bool mine;
}

/// The time under a group: its last message ([ticksFor], my last sent one,
/// decides the ticks; seen only moves forward, so it speaks for the group).
class ChatGroupTime extends ChatEntry {
  ChatGroupTime(this.last, {required this.mine, this.ticksFor});
  final ChatMessage last;
  final bool mine;
  final ChatMessage? ticksFor;
}

/// A check-in card, a line or an invite (6b-2), in time order with messages.
class ChatCardEntry extends ChatEntry {
  ChatCardEntry(this.card);
  final ChatCard card;
}

DateTime _inZone(DateTime t, tz.Location? zone) => zone == null ? t.toLocal() : tz.TZDateTime.from(t, zone);

DateTime _day(DateTime t, tz.Location? zone) {
  final l = _inZone(t, zone);
  return DateTime(l.year, l.month, l.day);
}

/// D20: messages live 24 hours, so a day is today or yesterday. Only a
/// pending invite can be older: it gets its date, e.g. "Mon 7 Dec".
String chatDayLabel(DateTime t, DateTime now, tz.Location? zone) {
  final d = _day(t, zone), today = _day(now, zone);
  if (d == today) return 'Today';
  if (d == DateTime(today.year, today.month, today.day - 1)) return 'Yesterday';
  return DateFormat('EEE d MMM').format(d);
}

/// Day labels, bubbles and a time under each group (D19, D20), with [cards]
/// (oldest first) merged in by time; a card ends a group. Messages past
/// [ChatMessage.deletesAt] are left out (D33).
List<ChatEntry> chatEntries(
  List<ChatMessage> all, {
  required String buddyId,
  required DateTime now,
  tz.Location? zone,
  List<ChatCard> cards = const [],
}) {
  final out = <ChatEntry>[];
  final s = all.where((m) => m.deletesAt.isAfter(now)).toList();
  // Messages keep their order; a card goes before the first newer message.
  final items = <Object>[];
  var c = 0;
  for (final m in s) {
    while (c < cards.length && !cards[c].at.isAfter(m.createdAt)) {
      items.add(cards[c++]);
    }
    items.add(m);
  }
  items.addAll(cards.skip(c));
  DateTime at(Object o) => o is ChatMessage ? o.createdAt : (o as ChatCard).at;
  bool sameGroup(Object a, Object b) =>
      a is ChatMessage &&
      b is ChatMessage &&
      (a.senderId == buddyId) == (b.senderId == buddyId) &&
      b.createdAt.difference(a.createdAt) <= chatGroupGap &&
      _day(a.createdAt, zone) == _day(b.createdAt, zone);

  var start = 0;
  for (var i = 0; i < items.length; i++) {
    final o = items[i];
    if (i == 0 || _day(at(items[i - 1]), zone) != _day(at(o), zone)) {
      out.add(ChatDayLabel(chatDayLabel(at(o), now, zone)));
    }
    if (o is ChatCard) {
      out.add(ChatCardEntry(o));
      continue;
    }
    final m = o as ChatMessage;
    final mine = m.senderId != buddyId;
    if (i == 0 || !sameGroup(items[i - 1], m)) start = i;
    out.add(ChatBubbleEntry(m, mine: mine));
    if (i + 1 == items.length || !sameGroup(m, items[i + 1])) {
      final sent = items.sublist(start, i + 1).whereType<ChatMessage>().where((g) => g.delivery == ChatDelivery.sent);
      out.add(ChatGroupTime(m, mine: mine, ticksFor: mine && sent.isNotEmpty ? sent.last : null));
    }
  }
  return out;
}

/// D34: "Sent 14:02 · deletes tomorrow 14:02".
String chatDetailsText(ChatMessage m, DateTime now, tz.Location? zone, String Function(DateTime) time) {
  final today = _day(now, zone);
  final sentDay = _day(m.createdAt, zone) == today ? '' : 'yesterday ';
  final goes = _day(m.deletesAt, zone) == today ? 'today' : 'tomorrow';
  return 'Sent $sentDay${time(m.createdAt)} · deletes $goes ${time(m.deletesAt)}';
}

/// D45: the minute cap never waits more than 60 s, so a longer wait is the
/// hour cap and says when it resets.
String chatRateLimitText(DateTime until, DateTime now, String Function(DateTime) time) =>
    until.difference(now) <= const Duration(seconds: 60)
    ? "You're sending fast. Try again in a moment."
    : "You've hit the hourly limit. You can send again at ${time(until)}.";

/// "N left" from 450 (D21), "N too many" past 500; null below 450.
String? chatCounterText(String text) {
  final n = chatLength(text);
  if (n < chatCounterFrom) return null;
  return n > chatMaxLength ? '${n - chatMaxLength} too many' : '${chatMaxLength - n} left';
}

/// One buddy conversation, text only (boards 16, 17, 22), on midnight on every
/// skin (dev/buddies_mountain_spec.md); its toasts are the app's own. Closes the
/// thread when it goes away; on app pause it only pauses it.
class ChatThreadPage extends StatefulWidget {
  const ChatThreadPage({
    super.key,
    required this.thread,
    required this.buddy,
    required this.avatar,
    required this.streak,
    required this.meIn,
    required this.buddyIn,
    required this.meColor,
    required this.buddyColor,
    required this.userId,
    this.now,
    this.loadCards,
    this.handshake,
    this.chat,
  });

  final ChatThread thread;

  /// The getFriends row: the name, and the profile the header opens (D18).
  final Map<String, dynamic> buddy;
  final Widget avatar;
  final int? streak;

  /// Null while it is not known who is in today: no ring then.
  final bool? meIn;
  final bool? buddyIn;
  final Color meColor;
  final Color buddyColor;

  /// For the one-time tip (remembered per user). Null: no tip.
  final String? userId;
  final DateTime Function()? now;

  /// The cards (oldest first), reloaded on each thread load and after the +
  /// sheet. Null: no cards. A failed load keeps what is shown.
  final Future<List<ChatCard>> Function()? loadCards;

  /// For the invite buttons; defaults to the real one.
  final HandshakeService? handshake;

  /// For mute, block and report; defaults to the session's.
  final ChatService? chat;

  @override
  State<ChatThreadPage> createState() => _ChatThreadPageState();
}

class _ChatThreadPageState extends State<ChatThreadPage> {
  final _text = TextEditingController();
  late final AppLifecycleListener _life;
  bool _tip = false; // not seen yet by this user
  bool _tipMarked = false;
  String? _detailsFor; // my long-pressed message
  List<ChatCard> _cards = const [];
  late int _cardsFor; // the thread load the cards were last asked for
  bool _cardsBusy = false, _cardsAgain = false;
  bool _acting = false; // an invite button call in flight
  final _removing = RunOnce();
  final _overlaps = <String, Map<String, dynamic>>{}; // accept's overlap answer per invite
  late final HandshakeService _hs = widget.handshake ?? HandshakeService();
  late final ChatService _chat = widget.chat ?? ChatService.session;

  ChatThread get _t => widget.thread;
  String get _name => widget.buddy['display_name'] as String? ?? 'Buddy';
  DateTime _now() => widget.now?.call() ?? _t.serverNow();

  @override
  void initState() {
    super.initState();
    _t.addListener(_changed);
    _text.addListener(_changed);
    // Not close: that would drop sending and failed messages.
    _life = AppLifecycleListener(onPause: _t.pause, onResume: _t.resume);
    _loadTip();
    _cardsFor = _t.loads;
    _loadCards();
  }

  /// At most one in flight plus one queued, like the thread's reload.
  Future<void> _loadCards() async {
    final load = widget.loadCards;
    if (load == null) return;
    if (_cardsBusy) {
      _cardsAgain = true;
      return;
    }
    _cardsBusy = true;
    try {
      do {
        _cardsAgain = false;
        try {
          final cards = await load();
          if (mounted) setState(() => _cards = cards);
        } catch (_) {} // keep what is shown
      } while (_cardsAgain && mounted);
    } finally {
      _cardsBusy = false;
    }
  }

  Future<void> _planWorkout() async {
    await ScheduleWorkoutSheet.show(context, buddyId: _t.buddyId, buddyName: _name);
    if (mounted) _loadCards();
  }

  /// Join, Can't or Can't make it. An overlap answer to Join is shown on the
  /// card, which then asks "Join anyway" (force), as Schedule does.
  Future<void> _invite(String id, Future<Map<String, dynamic>> Function() call, {bool join = false}) async {
    if (_acting) return;
    setState(() => _acting = true);
    try {
      final r = await call();
      if (mounted) setState(() => join && r['state'] == 'overlap' ? _overlaps[id] = r : _overlaps.remove(id));
    } catch (e) {
      if (mounted) showClayToast(context, StatusKind.danger, HandshakeError.from(e).message(name: _name));
    }
    if (!mounted) return;
    setState(() => _acting = false);
    _loadCards();
  }

  void _viewProfile() => showDialog<void>(
    context: context,
    builder: (_) => ProfileViewDialog(friendProfile: widget.buddy),
  );

  Future<void> _options() async {
    final choice = await showChatOptions(context, chat: _chat, buddyId: _t.buddyId, name: _name, buddies: !_ended);
    if (!mounted) return;
    switch (choice) {
      case ChatOption.profile:
        _viewProfile();
      case ChatOption.invite:
        _planWorkout();
      case ChatOption.report:
        showClayToast(context, StatusKind.info, 'Long-press a message from $_name to report it.');
      case ChatOption.block:
        _block();
      case ChatOption.remove:
        _removing.run(_remove);
      case null:
    }
  }

  /// Leaves the chat once they are removed, with whatever was opened over it
  /// in the meantime.
  Future<void> _remove() async {
    final route = ModalRoute.of(context);
    if (!await removeBuddy(context, id: _t.buddyId, name: _name) || !mounted) return;
    Navigator.of(context)
      ..popUntil((r) => r == route)
      ..pop();
  }

  /// Blocking ends the thread, so the Buddies list reloads when this page pops.
  Future<void> _block() async {
    final buddies = !_ended;
    final choice = await showDialog<ChatBlockChoice>(
      context: context,
      builder: (_) => ChatBlockDialog(
        chat: _chat,
        buddyId: _t.buddyId,
        name: _name,
        avatar: widget.avatar,
        streak: widget.streak,
        buddies: buddies,
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case ChatBlockChoice.blocked:
        showClayToast(context, StatusKind.success, buddies ? "Blocked. They're no longer your buddy." : 'Blocked.');
        Navigator.pop(context);
      case ChatBlockChoice.muteInstead:
        _options();
      case null:
    }
  }

  /// Long-press on the buddy's message (board 17).
  Future<void> _messageMenu(ChatMessage m) async {
    final action = await showChatMessageMenu(context, details: chatDetailsText(m, _now(), profileZone, _time));
    if (!mounted) return;
    switch (action) {
      case ChatMessageAction.copy:
        await Clipboard.setData(ClipboardData(text: m.body));
        if (mounted) showClayToast(context, StatusKind.success, 'Copied');
      case ChatMessageAction.report:
        showDialog<void>(
          context: context,
          builder: (_) => ChatReportDialog(chat: _chat, messageId: m.id, name: _name),
        );
      case null:
    }
  }

  String get _tipKey => 'chat_tip_seen_${widget.userId}';

  Future<void> _loadTip() async {
    if (widget.userId == null) return;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_tipKey) != true && mounted) setState(() => _tip = true);
  }

  /// The tip, once it is really on screen (an open thread): remembered then.
  bool get _showTip {
    if (!_tip || _t.status != ChatThreadStatus.open) return false;
    if (!_tipMarked) {
      _tipMarked = true;
      SharedPreferences.getInstance().then((p) => p.setBool(_tipKey, true));
    }
    return true;
  }

  void _changed() {
    if (!mounted) return;
    if (_t.loads != _cardsFor) {
      _cardsFor = _t.loads;
      _loadCards();
    }
    setState(() {});
  }

  @override
  void dispose() {
    _removing.dispose();
    _life.dispose();
    _t.removeListener(_changed);
    _t.close();
    _text.dispose();
    super.dispose();
  }

  String _time(DateTime t) => MaterialLocalizations.of(context).formatTimeOfDay(
    TimeOfDay.fromDateTime(_inZone(t, profileZone)),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );

  bool get _ended => _t.status == ChatThreadStatus.ended;

  /// Only into an open thread: while loading or after a failed load the
  /// message would be sent where it cannot be seen.
  bool get _canSend =>
      chatTextCheck(_text.text) == ChatSendCheck.ok &&
      _t.rateLimitedUntil == null &&
      _t.status == ChatThreadStatus.open;

  void _send() {
    if (!_canSend) return;
    if (_t.send(_text.text) == ChatSendCheck.ok) _text.clear();
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: midnightTheme(context),
    child: MidnightBackground(child: Builder(builder: _page)),
  );

  Widget _page(BuildContext context) {
    final c = AppColors.of(context);
    final limited = _t.rateLimitedUntil;
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        backgroundColor: MidnightColors.bar,
        foregroundColor: MidnightColors.text,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        shape: const Border(bottom: BorderSide(color: MidnightColors.barLine)),
        titleSpacing: 0,
        title: Semantics(
          button: true,
          excludeSemantics: true,
          label: '$_name. Opens profile.',
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: _viewProfile,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  widget.avatar,
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      _name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: MidnightColors.text),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          if (_ended || (widget.meIn != null && widget.buddyIn != null))
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: PairRing(
                size: 44,
                meColor: widget.meColor,
                buddyColor: widget.buddyColor,
                meIn: widget.meIn ?? false,
                buddyIn: widget.buddyIn ?? false,
                streak: widget.streak,
                ended: _ended,
                semanticLabel: _ended
                    ? "You're no longer buddies."
                    : pairRingLabel(_name, widget.streak, meIn: widget.meIn!, buddyIn: widget.buddyIn!),
              ),
            ),
          IconButton(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            onPressed: _options,
            icon: const Icon(Icons.more_horiz_rounded, color: MidnightColors.text, semanticLabel: 'Chat options'),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: false, // the bottom bar runs on under the system's own
        child: LayoutBuilder(
          builder: (_, box) => Column(
            children: [
              _note(box.maxHeight, const EdgeInsets.fromLTRB(16, 8, 16, 4), _pill()),
              // Pinned so it is seen; scrolls inside its share at large text.
              if (_showTip)
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: _tipCard(),
                  ),
                ),
              Expanded(child: _body(c)),
              if (limited != null && !_ended)
                _note(
                  box.maxHeight,
                  const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  Text(
                    chatRateLimitText(limited, _now(), _time),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12, color: MidnightColors.muted),
                  ),
                ),
              _bottomBar(_ended ? _endedNote() : _composer(c, box.maxHeight)),
            ],
          ),
        ),
      ),
    );
  }

  /// A line above or under the messages. [room]: the body's height; at large
  /// text with the keyboard up it scrolls in a fifth of that, as the box does.
  Widget _note(double room, EdgeInsets padding, Widget child) => ConstrainedBox(
    constraints: BoxConstraints(maxHeight: room / 5),
    child: SingleChildScrollView(padding: padding, child: child),
  );

  /// The same look as the top bar.
  Widget _bottomBar(Widget child) => Container(
    key: const ValueKey('chatBottomBar'),
    width: double.infinity,
    decoration: const BoxDecoration(
      color: MidnightColors.bar,
      border: Border(top: BorderSide(color: MidnightColors.barLine)),
    ),
    child: SafeArea(top: false, left: false, right: false, child: child),
  );

  Widget _pill() => Container(
    key: const ValueKey('chatPill'),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
    decoration: const ShapeDecoration(color: MidnightColors.note, shape: StadiumBorder()),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const ExcludeSemantics(child: Icon(Icons.schedule, size: 12, color: MidnightColors.muted)),
        const SizedBox(width: 4),
        const Flexible(
          child: Text(
            "Messages disappear 24 h after they're sent",
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: MidnightColors.muted),
          ),
        ),
      ],
    ),
  );

  Widget _body(AppColors c) {
    switch (_t.status) {
      case ChatThreadStatus.loading:
        return Center(
          child: Semantics(
            label: 'Loading messages',
            child: const CircularProgressIndicator(color: MidnightColors.muted),
          ),
        );
      case ChatThreadStatus.loadFailed:
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  "Couldn't load your messages.",
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, color: MidnightColors.muted),
                ),
                const SizedBox(height: 8),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: MidnightColors.text, minimumSize: const Size(48, 48)),
                  onPressed: _t.reload,
                  child: const Text('Try again'),
                ),
              ],
            ),
          ),
        );
      case ChatThreadStatus.open || ChatThreadStatus.ended:
        final now = _now();
        final entries = chatEntries(_t.messages, buddyId: _t.buddyId, now: now, zone: profileZone, cards: _cards);
        final items = <Widget>[
          if (entries.isEmpty && !_ended)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'No messages yet. Say hi to $_name.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, color: c.subtleText),
              ),
            ),
          for (final e in entries) _entry(e, c, now),
        ];
        // Reversed so the newest sits at the bottom, above the keyboard.
        return ListView.builder(
          reverse: true,
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
          itemCount: items.length,
          itemBuilder: (_, i) => items[items.length - 1 - i],
        );
    }
  }

  Widget _tipCard() => Container(
    key: const ValueKey('chatTip'),
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.fromLTRB(14, 12, 8, 4),
    decoration: BoxDecoration(color: MidnightColors.card, borderRadius: BorderRadius.circular(20)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.only(right: 6),
          child: Text(
            "Messages here disappear 24 h after they're sent. Your check-ins post here automatically.",
            style: TextStyle(fontSize: 14, color: MidnightColors.text),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            style: TextButton.styleFrom(foregroundColor: MidnightColors.text, minimumSize: const Size(48, 48)),
            onPressed: () => setState(() => _tip = false),
            child: const Text('Got it'),
          ),
        ),
      ],
    ),
  );

  Widget _entry(ChatEntry e, AppColors c, DateTime now) => switch (e) {
    ChatDayLabel(:final text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: MidnightColors.muted),
      ),
    ),
    ChatBubbleEntry(:final message, :final mine) => _bubble(message, mine, c, now),
    ChatCardEntry(:final card) => switch (card) {
      ChatCheckInCard() => _checkInCard(card),
      ChatBothInLine(:final streak) => _line(
        streak == null ? 'Both in' : 'Both in. Streak is now $streak',
        c.success,
        edge: MidnightColors.edge,
      ),
      ChatStreakEndedLine(:final lost) => _line(
        'Streak ended at $lost. Start a new one today.',
        MidnightColors.muted,
      ),
      ChatTogetherLine() => _line('30 days together', c.success),
      ChatInviteCard() => _inviteCard(card, c),
    },
    ChatGroupTime(:final last, :final mine, :final ticksFor) => Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 10),
      child: ExcludeSemantics(
        child: Row(
          mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
          children: [
            Text(_time(last.createdAt), style: const TextStyle(fontSize: 12, color: MidnightColors.muted)),
            if (ticksFor != null) ...[const SizedBox(width: 4), ChatTicks(seen: _t.seen(ticksFor))],
          ],
        ),
      ),
    ),
  };

  static const _round = Radius.circular(20), _tail = Radius.circular(6);

  Widget _bubble(ChatMessage m, bool mine, AppColors c, DateTime now) {
    final failed = m.delivery == ChatDelivery.failed;
    final sending = m.delivery == ChatDelivery.sending;
    final canRetry = failed && m.retryable && !_ended;
    final longPress = m.delivery != ChatDelivery.sent ? null : () => mine ? _toggleDetails(m) : _messageMenu(m);
    final details = _detailsFor == m.id && m.delivery == ChatDelivery.sent;
    final state = switch (m.delivery) {
      ChatDelivery.sending => 'Sending.',
      ChatDelivery.failed => canRetry ? 'Not sent. Double tap to retry.' : 'Not sent.',
      ChatDelivery.sent => mine ? (_t.seen(m) ? 'Seen.' : 'Sent.') : '',
    };
    final label = [
      '${mine ? 'You' : _name}: ${m.body}.',
      '${_time(m.createdAt)}.',
      if (state.isNotEmpty) state,
      if (details) '${chatDetailsText(m, now, profileZone, _time)}.',
    ].join(' ');

    final bubble = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: mine ? MidnightColors.text : MidnightColors.card,
        borderRadius: BorderRadius.only(
          topLeft: _round,
          topRight: _round,
          bottomRight: mine ? _tail : _round,
          bottomLeft: mine ? _round : _tail,
        ),
        border: failed ? Border.all(color: c.danger, width: 1.2) : null,
      ),
      child: Text(
        m.body,
        style: TextStyle(fontSize: 15, color: mine ? SceneColors.onButton : MidnightColors.text),
      ),
    );

    return Semantics(
      container: true,
      excludeSemantics: true,
      label: label,
      button: canRetry,
      onTap: canRetry ? () => _t.retry(m.id) : null,
      onLongPress: longPress,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: canRetry ? () => _t.retry(m.id) : null,
        onLongPress: longPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Column(
            crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (sending) ...[
                    const Icon(Icons.schedule, size: 12, color: MidnightColors.muted),
                    const SizedBox(width: 4),
                  ],
                  Flexible(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
                      child: Opacity(opacity: sending ? 0.55 : 1, child: bubble),
                    ),
                  ),
                ],
              ),
              if (failed)
                ConstrainedBox(
                  constraints: BoxConstraints(minHeight: canRetry ? 32 : 0),
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      canRetry ? 'Not sent · Tap to retry' : 'Not sent',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.danger),
                    ),
                  ),
                ),
              if (details)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    chatDetailsText(m, now, profileZone, _time),
                    style: const TextStyle(fontSize: 12, color: MidnightColors.muted),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  static final _cardBox = BoxDecoration(
    color: MidnightColors.card,
    borderRadius: BorderRadius.circular(20),
    border: Border.all(color: MidnightColors.line),
  );

  /// Board 16: mine on the right, theirs on the left; one spoken item.
  Widget _checkInCard(ChatCheckInCard k) {
    final what = '${k.mine ? 'You' : _name} checked in';
    final time = _time(k.at);
    return Align(
      alignment: k.mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Semantics(
        container: true,
        excludeSemantics: true,
        label: '$what. $time.',
        child: Container(
          key: ValueKey('checkIn-${k.mine}-${k.at.toIso8601String()}'),
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.fromLTRB(10, 8, 14, 8),
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
          decoration: _cardBox,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              PairRing(
                size: 36,
                meColor: widget.meColor,
                buddyColor: widget.buddyColor,
                meIn: k.meIn,
                buddyIn: k.buddyIn,
                semanticLabel: what,
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      what,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: MidnightColors.text),
                    ),
                    Text(time, style: const TextStyle(fontSize: 12, color: MidnightColors.muted)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// A quiet centered pill: both in, streak ended, 30 days together.
  Widget _line(String text, Color ink, {Color? edge}) => Center(
    child: Container(
      margin: const EdgeInsets.symmetric(vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: MidnightColors.card,
        borderRadius: BorderRadius.circular(999),
        border: edge == null ? null : Border.all(color: edge),
      ),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: ink),
      ),
    ),
  );

  /// Board 17: left-aligned. Buttons only on an invite sent to me.
  Widget _inviteCard(ChatInviteCard k, AppColors c) {
    final local = _inZone(k.plannedAt, profileZone);
    final when = '${DateFormat('EEE').format(local)} ${_time(k.plannedAt)} · ${k.minutes} min';
    final over = _overlaps[k.id];
    final state = k.sentByMe
        ? (k.accepted ? '$_name is in' : 'Waiting for $_name')
        : (k.accepted ? "You're in" : '$_name invited you');
    final answer = !k.sentByMe && !_ended; // an ended thread is read-only
    // One line each, smaller when the text is very large.
    // Faded while an answer is on its way.
    Widget words(String text) => Opacity(
      opacity: _acting ? .5 : 1,
      child: FittedBox(fit: BoxFit.scaleDown, child: Text(text)),
    );
    final outline = midnightButton(ink: MidnightColors.text);
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        key: ValueKey('invite-${k.id}'),
        margin: const EdgeInsets.symmetric(vertical: 4),
        width: 264,
        padding: const EdgeInsets.all(16),
        decoration: _cardBox,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              container: true,
              excludeSemantics: true,
              label: 'Workout invite. ${k.type}. $when. $state.',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.calendar_today_rounded, size: 14, color: c.warn),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'WORKOUT INVITE',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                            color: c.warn,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    k.type,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: MidnightColors.text),
                  ),
                  const SizedBox(height: 2),
                  Text(when, style: const TextStyle(fontSize: 13, color: MidnightColors.muted)),
                  if (k.sentByMe || k.accepted) ...[
                    const SizedBox(height: 6),
                    Text(
                      state,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: k.accepted ? FontWeight.w600 : FontWeight.w400,
                        color: k.accepted ? c.success : MidnightColors.muted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (answer && !k.accepted && over != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: c.warn.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: c.warn),
                ),
                child: Text(
                  'Overlaps with ${over['with_name']} at ${_time(DateTime.parse(over['with_planned_at'] as String))}. '
                  'You can keep both, but only one can run at a time.',
                  style: const TextStyle(fontSize: 13, color: MidnightColors.text),
                ),
              ),
            ],
            if (answer && !k.accepted) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      style: midnightButton(fill: MidnightColors.accept, ink: MidnightColors.onAccept),
                      onPressed: _acting
                          ? null
                          : () => _invite(k.id, () => _hs.accept(k.id, force: over != null), join: true),
                      child: words(over != null ? 'Join anyway' : 'Join'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton(
                      style: outline,
                      onPressed: _acting ? null : () => _invite(k.id, () => _hs.decline(k.id)),
                      child: words("Can't"),
                    ),
                  ),
                ],
              ),
            ],
            if (answer && k.accepted) ...[
              const SizedBox(height: 10),
              OutlinedButton(
                style: outline,
                onPressed: _acting ? null : () => _invite(k.id, () => _hs.cantMakeIt(k.id)),
                child: words("Can't make it"),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _toggleDetails(ChatMessage m) => setState(() => _detailsFor = _detailsFor == m.id ? null : m.id);

  Widget _endedNote() => Container(
    constraints: const BoxConstraints(minHeight: 56),
    alignment: Alignment.center,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    child: const Text(
      "You're no longer buddies",
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 14, color: MidnightColors.muted),
    ),
  );

  /// [room]: the body's height. The box grows to about a third of it, then
  /// scrolls, so large text with the keyboard up still fits (D51).
  Widget _composer(AppColors c, double room) {
    final counter = chatCounterText(_text.text);
    final over = chatTextCheck(_text.text) == ChatSendCheck.tooLong;
    final enabled = _canSend;
    const none = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(24)),
      borderSide: BorderSide.none,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (counter != null)
            Padding(
              padding: const EdgeInsets.only(right: 72, bottom: 4),
              // One line, smaller when the text is very large.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  counter,
                  key: const ValueKey('chatCounter'),
                  style: TextStyle(fontSize: 12, color: over ? c.danger : MidnightColors.muted),
                ),
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              // Not on an ended thread: the ended bar replaces the composer.
              Semantics(
                button: true,
                label: 'Plan a workout with $_name',
                excludeSemantics: true,
                onTap: _planWorkout,
                child: Material(
                  key: const ValueKey('chatPlan'),
                  color: MidnightColors.card,
                  shape: const CircleBorder(side: BorderSide(color: MidnightColors.edge)),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: _planWorkout,
                    child: const SizedBox.square(
                      dimension: 48,
                      child: Icon(Icons.add_rounded, color: MidnightColors.text),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: room / 3),
                  child: TextField(
                    controller: _text,
                    autofocus: true, // D17
                    minLines: 1,
                    maxLines: null,
                    // D23: Enter is a new line; only the button sends.
                    keyboardType: TextInputType.multiline,
                    textInputAction: TextInputAction.newline,
                    textCapitalization: TextCapitalization.sentences,
                    cursorColor: MidnightColors.text,
                    style: const TextStyle(fontSize: 16, height: 24 / 16, color: MidnightColors.text),
                    decoration: InputDecoration(
                      hintText: 'Message $_name',
                      hintMaxLines: 1,
                      hintStyle: const TextStyle(
                        fontSize: 16,
                        height: 24 / 16,
                        color: MidnightColors.muted,
                        overflow: TextOverflow.ellipsis,
                      ),
                      filled: true,
                      fillColor: MidnightColors.card,
                      border: none,
                      enabledBorder: none,
                      focusedBorder: none,
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Semantics(
                button: true,
                enabled: enabled,
                label: 'Send',
                excludeSemantics: true,
                onTap: enabled ? _send : null,
                child: Material(
                  key: const ValueKey('chatSend'),
                  color: enabled ? MidnightColors.text : MidnightColors.card,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: enabled ? _send : null,
                    child: SizedBox.square(
                      dimension: 48,
                      child: Icon(
                        Icons.arrow_upward_rounded,
                        color: enabled ? SceneColors.onButton : MidnightColors.muted,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// D29/D30: one muted tick = sent, two green ticks = seen.
class ChatTicks extends StatelessWidget {
  const ChatTicks({super.key, required this.seen});
  final bool seen;

  @override
  Widget build(BuildContext context) => Semantics(
    label: seen ? 'Seen' : 'Sent',
    child: Icon(
      seen ? Icons.done_all : Icons.done,
      size: 14,
      color: seen ? MidnightColors.seen : MidnightColors.muted,
    ),
  );
}
