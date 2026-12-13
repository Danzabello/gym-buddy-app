import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import '../services/chat_service.dart';
import '../services/tab_refresh.dart' show profileZone;
import '../theme/app_theme.dart';
import '../widgets/buddy_chat_row.dart' show pairRingLabel;
import '../widgets/pair_ring.dart';
import '../widgets/profile_view_dialog.dart';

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

DateTime _inZone(DateTime t, tz.Location? zone) => zone == null ? t.toLocal() : tz.TZDateTime.from(t, zone);

DateTime _day(DateTime t, tz.Location? zone) {
  final l = _inZone(t, zone);
  return DateTime(l.year, l.month, l.day);
}

/// D20: messages live 24 hours, so a day is today or yesterday.
String chatDayLabel(DateTime t, DateTime now, tz.Location? zone) =>
    _day(t, zone) == _day(now, zone) ? 'Today' : 'Yesterday';

/// Day labels, bubbles and a time under each group (D19, D20). Messages past
/// [ChatMessage.deletesAt] are left out (D33).
List<ChatEntry> chatEntries(
  List<ChatMessage> all, {
  required String buddyId,
  required DateTime now,
  tz.Location? zone,
}) {
  final out = <ChatEntry>[];
  final s = all.where((m) => m.deletesAt.isAfter(now)).toList();
  bool sameGroup(int a, int b) =>
      (s[a].senderId == buddyId) == (s[b].senderId == buddyId) &&
      s[b].createdAt.difference(s[a].createdAt) <= chatGroupGap &&
      _day(s[a].createdAt, zone) == _day(s[b].createdAt, zone);

  var start = 0;
  for (var i = 0; i < s.length; i++) {
    final m = s[i];
    final mine = m.senderId != buddyId;
    if (i == 0 || _day(s[i - 1].createdAt, zone) != _day(m.createdAt, zone)) {
      out.add(ChatDayLabel(chatDayLabel(m.createdAt, now, zone)));
    }
    if (i > 0 && !sameGroup(i - 1, i)) start = i;
    out.add(ChatBubbleEntry(m, mine: mine));
    if (i + 1 == s.length || !sameGroup(i, i + 1)) {
      final sent = s.sublist(start, i + 1).where((g) => g.delivery == ChatDelivery.sent);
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

/// One buddy conversation, text only (boards 16, 17, 22). Closes the thread
/// when it goes away; on app pause it only pauses it.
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
  });

  final ChatThread thread;

  /// The getFriends row: the name, and the profile the header opens (D18).
  final Map<String, dynamic> buddy;
  final Widget avatar;
  final int? streak;
  final bool meIn;
  final bool buddyIn;
  final Color meColor;
  final Color buddyColor;

  /// For the one-time tip (remembered per user). Null: no tip.
  final String? userId;
  final DateTime Function()? now;

  @override
  State<ChatThreadPage> createState() => _ChatThreadPageState();
}

class _ChatThreadPageState extends State<ChatThreadPage> {
  final _text = TextEditingController();
  late final AppLifecycleListener _life;
  bool _tip = false; // not seen yet by this user
  bool _tipMarked = false;
  String? _detailsFor; // the long-pressed message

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
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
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
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final cs = Theme.of(context).colorScheme;
    final limited = _t.rateLimitedUntil;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Semantics(
          button: true,
          excludeSemantics: true,
          label: '$_name. Opens profile.',
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => ProfileViewDialog(friendProfile: widget.buddy),
            ),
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
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: cs.onSurface),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: PairRing(
              size: 44,
              meColor: widget.meColor,
              buddyColor: widget.buddyColor,
              meIn: widget.meIn,
              buddyIn: widget.buddyIn,
              streak: widget.streak,
              ended: _ended,
              semanticLabel: _ended
                  ? "You're no longer buddies."
                  : pairRingLabel(_name, widget.streak, meIn: widget.meIn, buddyIn: widget.buddyIn),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (_, box) => Column(
            children: [
              Padding(padding: const EdgeInsets.only(top: 4, bottom: 4), child: _pill(c)),
              // Pinned so it is seen; scrolls inside its share at large text.
              if (_showTip)
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: _tipCard(c, cs),
                  ),
                ),
              Expanded(child: _body(c, cs)),
              if (limited != null && !_ended)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                  child: Text(
                    chatRateLimitText(limited, _now(), _time),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: c.subtleText),
                  ),
                ),
              _ended ? _endedBar(c) : _composer(c, cs, box.maxHeight),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pill(AppColors c) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: c.sectionBackground,
      borderRadius: BorderRadius.circular(999),
      border: Border.all(color: c.cardBorder, width: 0.5),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ExcludeSemantics(child: Icon(Icons.schedule, size: 12, color: c.subtleText)),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            'Messages disappear after 24 hours',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: c.subtleText),
          ),
        ),
      ],
    ),
  );

  Widget _body(AppColors c, ColorScheme cs) {
    switch (_t.status) {
      case ChatThreadStatus.loading:
        return Center(
          child: Semantics(
            label: 'Loading messages',
            child: CircularProgressIndicator(color: c.subtleText),
          ),
        );
      case ChatThreadStatus.loadFailed:
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  "Couldn't load your messages.",
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, color: c.subtleText),
                ),
                const SizedBox(height: 8),
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: cs.onSurface, minimumSize: const Size(48, 48)),
                  onPressed: _t.reload,
                  child: const Text('Try again'),
                ),
              ],
            ),
          ),
        );
      case ChatThreadStatus.open || ChatThreadStatus.ended:
        final now = _now();
        final entries = chatEntries(_t.messages, buddyId: _t.buddyId, now: now, zone: profileZone);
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
          for (final e in entries) _entry(e, c, cs, now),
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

  Widget _tipCard(AppColors c, ColorScheme cs) => Container(
    key: const ValueKey('chatTip'),
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.fromLTRB(14, 12, 8, 4),
    decoration: BoxDecoration(
      color: c.cardBackground,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: c.cardBorder, width: 0.5),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Messages last 24 hours',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: cs.onSurface),
        ),
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.only(right: 6),
          child: Text(
            "Each message deletes itself 24 hours after it's sent, for both of you. Long-press one to see when.",
            style: TextStyle(fontSize: 13, color: c.subtleText),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            style: TextButton.styleFrom(foregroundColor: cs.onSurface, minimumSize: const Size(48, 48)),
            onPressed: () => setState(() => _tip = false),
            child: const Text('Got it'),
          ),
        ),
      ],
    ),
  );

  Widget _entry(ChatEntry e, AppColors c, ColorScheme cs, DateTime now) => switch (e) {
    ChatDayLabel(:final text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.subtleText),
      ),
    ),
    ChatBubbleEntry(:final message, :final mine) => _bubble(message, mine, c, cs, now),
    ChatGroupTime(:final last, :final mine, :final ticksFor) => Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 10),
      child: ExcludeSemantics(
        child: Row(
          mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
          children: [
            Text(_time(last.createdAt), style: TextStyle(fontSize: 11, color: c.subtleText)),
            if (ticksFor != null) ...[const SizedBox(width: 4), ChatTicks(seen: _t.seen(ticksFor))],
          ],
        ),
      ),
    ),
  };

  Widget _bubble(ChatMessage m, bool mine, AppColors c, ColorScheme cs, DateTime now) {
    final fill = mine ? c.tint(cs.primary) : c.cardBackground;
    final failed = m.delivery == ChatDelivery.failed;
    final sending = m.delivery == ChatDelivery.sending;
    final canRetry = failed && m.retryable && !_ended;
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
        color: fill,
        borderRadius: BorderRadius.circular(16),
        border: failed
            ? Border.all(color: c.danger.withValues(alpha: 0.6), width: 1.2)
            : mine
            ? null
            : Border.all(color: c.cardBorder, width: 0.5),
      ),
      child: Text(m.body, style: TextStyle(fontSize: 15, color: c.readableForeground(fill))),
    );

    return Semantics(
      container: true,
      excludeSemantics: true,
      label: label,
      button: canRetry,
      onTap: canRetry ? () => _t.retry(m.id) : null,
      onLongPress: m.delivery == ChatDelivery.sent ? () => _toggleDetails(m) : null,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: canRetry ? () => _t.retry(m.id) : null,
        onLongPress: m.delivery == ChatDelivery.sent ? () => _toggleDetails(m) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Column(
            crossAxisAlignment: mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: mine ? MainAxisAlignment.end : MainAxisAlignment.start,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (sending) ...[Icon(Icons.schedule, size: 12, color: c.subtleText), const SizedBox(width: 4)],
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
                    style: TextStyle(fontSize: 12, color: c.subtleText),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _toggleDetails(ChatMessage m) => setState(() => _detailsFor = _detailsFor == m.id ? null : m.id);

  Widget _endedBar(AppColors c) => Container(
    constraints: const BoxConstraints(minHeight: 56),
    alignment: Alignment.center,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    child: Text(
      "You're no longer buddies",
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 14, color: c.subtleText),
    ),
  );

  /// [room]: the body's height. The box grows to about a third of it, then
  /// scrolls, so large text with the keyboard up still fits (D51).
  Widget _composer(AppColors c, ColorScheme cs, double room) {
    final counter = chatCounterText(_text.text);
    final over = chatTextCheck(_text.text) == ChatSendCheck.tooLong;
    final enabled = _canSend;
    final sendFill = enabled ? c.actionDeep : c.sectionBackground;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (counter != null)
            Padding(
              padding: const EdgeInsets.only(right: 60, bottom: 2),
              child: Text(
                counter,
                key: const ValueKey('chatCounter'),
                style: TextStyle(fontSize: 12, color: over ? c.danger : c.subtleText),
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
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
                    decoration: InputDecoration(
                      hintText: 'Message $_name',
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
                  color: sendFill,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: enabled ? _send : null,
                    child: SizedBox.square(
                      dimension: 48,
                      child: Icon(
                        Icons.arrow_upward_rounded,
                        color: enabled ? c.readableForeground(sendFill) : c.subtleText,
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

/// D29/D30: one grey tick = sent, two emerald ticks = seen.
class ChatTicks extends StatelessWidget {
  const ChatTicks({super.key, required this.seen});
  final bool seen;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Semantics(
      label: seen ? 'Seen' : 'Sent',
      child: Icon(seen ? Icons.done_all : Icons.done, size: 14, color: seen ? c.successGreen : c.subtleText),
    );
  }
}
