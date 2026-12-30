import 'package:flutter/material.dart';

import '../home/scene_colors.dart';
import '../services/chat_service.dart';
import '../theme/app_theme.dart';
import '../utils/run_once.dart';
import 'midnight_dialog.dart';
import 'midnight_sheet.dart';
import 'pair_ring.dart';
import 'status_toast.dart';

/// Boards 18 and 19: the thread's options sheet, the block dialog, the menu on
/// a buddy's message and the report confirm, on midnight on every skin
/// (dev/buddies_mountain_spec.md). Nothing here prints anything.

/// "Muted for 5 more hours", rounded up, so never 0.
String chatMutedLine(DateTime? until, DateTime now) {
  if (until == null) return 'Muted until you turn it back on';
  final left = until.difference(now);
  final hours = (left.inMinutes / 60).ceil().clamp(1, 1 << 31);
  if (hours <= 24) return 'Muted for $hours more ${hours == 1 ? 'hour' : 'hours'}';
  final days = (hours / 24).ceil();
  return 'Muted for $days more days';
}

/// The option to preselect. The server keeps only the end time, so a week's
/// mute in its last 8 hours reads as "For 8 hours".
ChatMuteFor chatMuteChoice(DateTime? until, DateTime now) => until == null
    ? ChatMuteFor.untilOff
    : until.difference(now) > const Duration(hours: 8)
    ? ChatMuteFor.oneWeek
    : ChatMuteFor.eightHours;

/// What the options sheet leaves to the page; muting it does itself.
enum ChatOption { profile, invite, report, block, remove }

Future<ChatOption?> showChatOptions(
  BuildContext context, {
  required ChatService chat,
  required String buddyId,
  required String name,

  /// False once they are no longer buddies: then no mute, invite or remove.
  required bool buddies,
}) => showMidnightSheet(context, _OptionsSheet(chat: chat, buddyId: buddyId, name: name, buddies: buddies));

enum ChatMessageAction { copy, report }

/// The long-press menu on a buddy's message; [details] is its D34 line.
Future<ChatMessageAction?> showChatMessageMenu(BuildContext context, {required String details}) => showMidnightSheet(
  context,
  Builder(
    builder: (context) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
          child: Text(details, style: const TextStyle(fontSize: 12, color: MidnightColors.muted)),
        ),
        MidnightRow(
          icon: Icons.copy_outlined,
          title: 'Copy',
          onTap: () => Navigator.pop(context, ChatMessageAction.copy),
        ),
        MidnightRow(
          icon: Icons.flag_outlined,
          title: 'Report',
          danger: true,
          onTap: () => Navigator.pop(context, ChatMessageAction.report),
        ),
      ],
    ),
  ),
);

class _OptionsSheet extends StatefulWidget {
  const _OptionsSheet({required this.chat, required this.buddyId, required this.name, required this.buddies});

  final ChatService chat;
  final String buddyId;
  final String name;

  final bool buddies;

  @override
  State<_OptionsSheet> createState() => _OptionsSheetState();
}

class _OptionsSheetState extends State<_OptionsSheet> {
  bool _muted = false, _busy = false;
  DateTime? _until;
  String? _error;

  // Every choice closes the sheet, so one per sheet.
  final _once = RunOnce();
  void _choose(ChatOption option) => _once.latch(() => Navigator.pop(context, option));

  @override
  void dispose() {
    _once.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (widget.buddies) _loadMute();
  }

  Future<void> _loadMute() async {
    try {
      final mutes = await widget.chat.loadMutes();
      if (!mounted) return;
      setState(() {
        _muted = mutes.containsKey(widget.buddyId);
        _until = mutes[widget.buddyId];
      });
    } catch (_) {
      if (mounted) setState(() => _error = "Couldn't check your mute setting. You can still choose one.");
    }
  }

  /// Done: a toast and the sheet closes. Failed: it stays, with [failed].
  Future<void> _set(Future<bool> Function() call, String done, String failed) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await call();
    if (!mounted) return;
    if (ok) {
      // The navigator's context: a toast keeps the app's own colours.
      showClayToast(Navigator.of(context).context, StatusKind.success, done);
      Navigator.pop(context);
    } else {
      setState(() {
        _busy = false;
        _error = failed;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.chat.serverNow();
    final chosen = _muted ? chatMuteChoice(_until, now) : null;

    Widget option(ChatMuteFor howLong, String title, String label, String done) => MidnightRow(
      title: title,
      label: label,
      selected: chosen == howLong,
      onTap: () => _set(
        () => widget.chat.mute(widget.buddyId, howLong),
        done,
        "Couldn't mute ${widget.name}. Please try again.",
      ),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        MidnightRow(
          icon: Icons.person_outline,
          title: 'View profile',
          line: 'Current and best streak',
          onTap: () => _choose(ChatOption.profile),
        ),
        if (widget.buddies) ...[
          MidnightRow(
            icon: Icons.fitness_center_outlined,
            title: 'Invite to workout',
            line: 'Schedule a session together',
            onTap: () => _choose(ChatOption.invite),
          ),
          const MidnightRow(
            icon: Icons.notifications_off_outlined,
            title: 'Mute notifications',
            line: 'Messages still arrive, no buzz',
          ),
          // Above the options: the sheet grows upwards, so when this arrives
          // nothing below it moves under a finger.
          if (_muted)
            MidnightRow(
              icon: Icons.notifications_outlined,
              title: 'Unmute',
              line: chatMutedLine(_until, now),
              label: 'Unmute ${widget.name}. ${chatMutedLine(_until, now)}.',
              onTap: () => _set(
                () => widget.chat.unmute(widget.buddyId),
                'Unmuted',
                "Couldn't unmute ${widget.name}. Please try again.",
              ),
            ),
          if (_error != null) _ErrorLine(_error!, align: TextAlign.start),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
            child: Semantics(
              header: true,
              child: const Text(
                'Mute for',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: MidnightColors.muted),
              ),
            ),
          ),
          option(ChatMuteFor.eightHours, 'For 8 hours', 'Mute for 8 hours', 'Muted for 8 hours'),
          option(ChatMuteFor.oneWeek, 'For 1 week', 'Mute for 1 week', 'Muted for 1 week'),
          option(
            ChatMuteFor.untilOff,
            'Until I turn it back on',
            'Mute until I turn it back on',
            'Muted until you turn it back on',
          ),
        ],
        const Divider(height: 17, thickness: 1, indent: 20, endIndent: 20, color: MidnightColors.line),
        MidnightRow(
          icon: Icons.flag_outlined,
          title: 'Report a message',
          line: 'Long-press the message to report it',
          danger: true,
          onTap: () => _choose(ChatOption.report),
        ),
        MidnightRow(
          icon: Icons.block,
          title: 'Block ${widget.name}',
          line: widget.buddies ? 'Also removes them as your buddy' : null,
          danger: true,
          onTap: () => _choose(ChatOption.block),
        ),
        if (widget.buddies)
          MidnightRow(
            icon: Icons.person_remove_outlined,
            title: 'Remove buddy',
            line: 'Deletes your shared streak',
            danger: true,
            onTap: () => _choose(ChatOption.remove),
          ),
      ],
    );
  }
}

/// Why it did not work, read aloud when it appears.
class _ErrorLine extends StatelessWidget {
  const _ErrorLine(this.text, {this.align = TextAlign.center});
  final String text;
  final TextAlign align;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: Text(
        text,
        textAlign: align,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: MidnightColors.text),
      ),
    ),
  );
}

/// The shared look of the two confirm dialogs: a red button, then Cancel. It
/// cannot be dismissed while [busy].
class _ConfirmDialog extends StatelessWidget {
  const _ConfirmDialog({
    this.top,
    required this.title,
    required this.body,
    required this.confirm,
    required this.onConfirm,
    required this.busy,
    this.error,
    this.bottom,
  });

  final Widget? top;
  final String title;
  final InlineSpan body;
  final String confirm;
  final VoidCallback onConfirm;
  final bool busy;
  final String? error;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) => Theme(
    data: midnightTheme(context),
    child: Builder(builder: _dialog),
  );

  Widget _dialog(BuildContext context) {
    final c = AppColors.of(context);
    return PopScope(
      canPop: !busy,
      child: Dialog(
        backgroundColor: MidnightColors.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(24, 24, 24, bottom == null ? 24 : 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (top != null) ...[Center(child: top), const SizedBox(height: 16)],
              Text(
                title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: MidnightColors.text),
              ),
              const SizedBox(height: 8),
              Text.rich(
                body,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14, height: 1.4, color: MidnightColors.muted),
              ),
              if (error != null) _ErrorLine(error!),
              const SizedBox(height: 16),
              Opacity(
                opacity: busy ? .5 : 1,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FilledButton(
                      style: midnightButton(fill: c.danger, ink: c.readableForeground(c.danger)),
                      onPressed: busy ? null : onConfirm,
                      child: Text(confirm, textAlign: TextAlign.center),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      style: midnightButton(ink: MidnightColors.text),
                      onPressed: busy ? null : () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                  ],
                ),
              ),
              ?bottom,
            ],
          ),
        ),
      ),
    );
  }
}

enum ChatBlockChoice { blocked, muteInstead }

/// "Block {name}?" Null when cancelled. [streak] is the pair's, null when
/// unknown; [buddies] is false once they are no longer buddies.
class ChatBlockDialog extends StatefulWidget {
  const ChatBlockDialog({
    super.key,
    required this.chat,
    required this.buddyId,
    required this.name,
    required this.avatar,
    required this.streak,
    required this.buddies,
  });

  final ChatService chat;
  final String buddyId;
  final String name;
  final Widget avatar;
  final int? streak;
  final bool buddies;

  @override
  State<ChatBlockDialog> createState() => _ChatBlockDialogState();
}

class _ChatBlockDialogState extends State<ChatBlockDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _block() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final ok = await widget.chat.block(widget.buddyId);
    if (!mounted) return;
    if (ok) return Navigator.pop(context, ChatBlockChoice.blocked);
    setState(() {
      _busy = false;
      _error = "Couldn't block ${widget.name}. Please try again.";
    });
  }

  InlineSpan get _body {
    final n = widget.streak ?? 0;
    const cant = "They can't message you or add you again. You can unblock in Settings";
    if (!widget.buddies) return const TextSpan(text: '$cant.');
    if (n == 0) {
      return const TextSpan(text: "This removes them as your buddy. $cant, but that won't add them back.");
    }
    return TextSpan(
      children: [
        const TextSpan(text: 'This removes them as your buddy and ends your '),
        TextSpan(
          text: '$n',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        const TextSpan(text: "-day streak. $cant, but the streak won't come back."),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return _ConfirmDialog(
      top: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          PairRing(
            size: 96,
            meColor: MidnightColors.muted,
            buddyColor: MidnightColors.muted,
            meIn: false,
            buddyIn: false,
            ended: true,
            semanticLabel: 'Streak ends at 0',
          ),
          // Over the ring's own 0, which moves to the badge.
          ExcludeSemantics(
            child: SizedBox.square(
              dimension: 56,
              child: DecoratedBox(
                decoration: const BoxDecoration(color: MidnightColors.card, shape: BoxShape.circle),
                child: FittedBox(child: widget.avatar),
              ),
            ),
          ),
          Positioned(
            bottom: -6,
            child: ExcludeSemantics(
              child: Container(
                key: const ValueKey('blockZero'),
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: MidnightColors.card,
                  shape: BoxShape.circle,
                  border: Border.all(color: MidnightColors.muted),
                ),
                child: const Text(
                  '0',
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(fontSize: 14, height: 1, fontWeight: FontWeight.w800, color: MidnightColors.muted),
                ),
              ),
            ),
          ),
        ],
      ),
      title: 'Block ${widget.name}?',
      body: _body,
      confirm: widget.buddies ? 'Block and remove' : 'Block',
      onConfirm: _block,
      busy: _busy,
      error: _error,
      bottom: !widget.buddies
          ? null
          : Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text('Just need a break?', style: TextStyle(fontSize: 12, color: MidnightColors.muted)),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: MidnightColors.text,
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    textStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      decoration: TextDecoration.underline,
                    ),
                  ),
                  onPressed: _busy ? null : () => Navigator.pop(context, ChatBlockChoice.muteInstead),
                  child: const Text('Mute instead'),
                ),
              ],
            ),
    );
  }
}

/// The small report confirm. Always sends "other": the server keeps the
/// message and its neighbours, and a reason picker has no approved board.
class ChatReportDialog extends StatefulWidget {
  const ChatReportDialog({super.key, required this.chat, required this.messageId, required this.name});

  final ChatService chat;
  final String messageId;
  final String name;

  @override
  State<ChatReportDialog> createState() => _ChatReportDialogState();
}

class _ChatReportDialogState extends State<ChatReportDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _report() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = await widget.chat.report(messageId: widget.messageId, reason: ChatReportReason.other);
    if (!mounted) return;
    // Trying again helps only after the last two, so they stay in the dialog.
    final (kind, text) = switch (r) {
      ChatReportStatus.reported => (StatusKind.success, 'Reported. Thank you.'),
      ChatReportStatus.alreadyReported => (StatusKind.info, 'You already reported this message.'),
      ChatReportStatus.messageGone => (
        StatusKind.info,
        "This message is no longer available, so it can't be reported.",
      ),
      ChatReportStatus.rateLimited => (StatusKind.info, "You've sent a lot of reports today. Try again tomorrow."),
      ChatReportStatus.offline => (null, 'No connection. Please try again.'),
      ChatReportStatus.error => (null, "Couldn't send your report. Please try again."),
    };
    if (kind == null) {
      setState(() {
        _busy = false;
        _error = text;
      });
      return;
    }
    showClayToast(context, kind, text);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => _ConfirmDialog(
    title: 'Report this message?',
    body: TextSpan(text: "We'll review it and the messages around it. ${widget.name} won't be told."),
    confirm: 'Report',
    onConfirm: _report,
    busy: _busy,
    error: _error,
  );
}
