import 'package:flutter/material.dart';

import '../services/chat_service.dart';
import '../theme/app_theme.dart';
import 'pair_ring.dart';
import 'status_toast.dart';

/// Boards 18 and 19: the thread's options sheet, the block dialog, the menu on
/// a buddy's message and the report confirm. Nothing here prints anything.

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
enum ChatOption { profile, report, block }

Future<ChatOption?> showChatOptions(
  BuildContext context, {
  required ChatService chat,
  required String buddyId,
  required String name,
  required bool canMute,
}) => _sheet(context, _OptionsSheet(chat: chat, buddyId: buddyId, name: name, canMute: canMute));

enum ChatMessageAction { copy, report }

/// The long-press menu on a buddy's message; [details] is its D34 line.
Future<ChatMessageAction?> showChatMessageMenu(BuildContext context, {required String details}) => _sheet(
  context,
  Builder(
    builder: (context) {
      final c = AppColors.of(context);
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Text(details, style: TextStyle(fontSize: 12, color: c.subtleText)),
          ),
          _Row(title: 'Copy', onTap: () => Navigator.pop(context, ChatMessageAction.copy)),
          _Row(title: 'Report', color: c.danger, onTap: () => Navigator.pop(context, ChatMessageAction.report)),
        ],
      );
    },
  ),
);

Future<T?> _sheet<T>(BuildContext context, Widget child) {
  final c = AppColors.of(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: c.cardBackground,
    clipBehavior: Clip.antiAlias,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (_) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(top: 12, bottom: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 36,
              height: 4,
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(color: c.cardBorder, borderRadius: BorderRadius.circular(2)),
            ),
            child,
          ],
        ),
      ),
    ),
  );
}

/// One 52 px row, spoken as one item. [selected] makes it a radio option.
class _Row extends StatelessWidget {
  const _Row({
    required this.title,
    this.subtitle,
    this.color,
    this.chevron = false,
    this.selected,
    this.label,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final Color? color;
  final bool chevron;
  final bool? selected;
  final String? label;

  /// Null and not a radio: plain text, not a button.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final cs = Theme.of(context).colorScheme;
    final radio = selected != null;
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: !radio && onTap != null,
      inMutuallyExclusiveGroup: radio ? true : null,
      checked: selected,
      label: label ?? (subtitle == null ? title : '$title. $subtitle.'),
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
          child: Row(
            children: [
              if (radio) ...[
                Icon(
                  selected! ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                  size: 22,
                  color: selected! ? cs.primary : c.subtleText,
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: radio ? 15 : 16,
                        fontWeight: radio ? FontWeight.w500 : FontWeight.w700,
                        color: color ?? cs.onSurface,
                      ),
                    ),
                    if (subtitle != null) Text(subtitle!, style: TextStyle(fontSize: 12, color: c.subtleText)),
                  ],
                ),
              ),
              if (chevron) Icon(Icons.chevron_right_rounded, size: 20, color: c.subtleText),
            ],
          ),
        ),
      ),
    );
  }
}

class _OptionsSheet extends StatefulWidget {
  const _OptionsSheet({required this.chat, required this.buddyId, required this.name, required this.canMute});

  final ChatService chat;
  final String buddyId;
  final String name;

  /// False once they are no longer buddies: the server refuses the mute.
  final bool canMute;

  @override
  State<_OptionsSheet> createState() => _OptionsSheetState();
}

class _OptionsSheetState extends State<_OptionsSheet> {
  bool _muted = false, _busy = false;
  DateTime? _until;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.canMute) _loadMute();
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
      showClayToast(context, StatusKind.success, done);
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
    final c = AppColors.of(context);
    final now = widget.chat.serverNow();
    final chosen = _muted ? chatMuteChoice(_until, now) : null;

    Widget option(ChatMuteFor howLong, String title, String label, String done) => _Row(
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
        _Row(
          title: 'View profile',
          subtitle: 'Current and best streak',
          chevron: true,
          onTap: () => Navigator.pop(context, ChatOption.profile),
        ),
        if (widget.canMute) ...[
          const _Row(title: 'Mute notifications', subtitle: 'Messages still arrive, no buzz'),
          // Above the options: the sheet grows upwards, so when this arrives
          // nothing below it moves under a finger.
          if (_muted)
            _Row(
              title: 'Unmute',
              subtitle: chatMutedLine(_until, now),
              label: 'Unmute ${widget.name}. ${chatMutedLine(_until, now)}.',
              onTap: () => _set(
                () => widget.chat.unmute(widget.buddyId),
                'Unmuted',
                "Couldn't unmute ${widget.name}. Please try again.",
              ),
            ),
          if (_error != null) _ErrorLine(_error!, align: TextAlign.start),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
            child: Semantics(
              header: true,
              child: Text(
                'Mute for',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c.subtleText),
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
        Divider(height: 17, thickness: 1, indent: 20, endIndent: 20, color: c.divider),
        _Row(
          title: 'Report a message',
          subtitle: 'Long-press the message to report it',
          color: c.danger,
          onTap: () => Navigator.pop(context, ChatOption.report),
        ),
        _Row(
          title: 'Block ${widget.name}',
          subtitle: widget.canMute ? 'Also removes them as your buddy' : null,
          color: c.danger,
          onTap: () => Navigator.pop(context, ChatOption.block),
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
        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.onSurface),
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
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final cs = Theme.of(context).colorScheme;
    return PopScope(
      canPop: !busy,
      child: Dialog(
        backgroundColor: c.cardBackground,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 12),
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
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: cs.onSurface),
              ),
              const SizedBox(height: 8),
              Text.rich(
                body,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, height: 1.4, color: c.subtleText),
              ),
              if (error != null) _ErrorLine(error!),
              const SizedBox(height: 16),
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  backgroundColor: c.danger,
                  foregroundColor: c.readableForeground(c.danger),
                ),
                onPressed: busy ? null : onConfirm,
                child: Text(confirm, textAlign: TextAlign.center),
              ),
              TextButton(
                style: TextButton.styleFrom(foregroundColor: cs.onSurface, minimumSize: const Size.fromHeight(48)),
                onPressed: busy ? null : () => Navigator.pop(context),
                child: const Text('Cancel'),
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
    final c = AppColors.of(context);
    final cs = Theme.of(context).colorScheme;
    return _ConfirmDialog(
      top: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          PairRing(
            size: 96,
            meColor: c.inkMuted,
            buddyColor: c.inkMuted,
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
                decoration: BoxDecoration(color: c.cardBackground, shape: BoxShape.circle),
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
                  color: c.cardBackground,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.inkMuted),
                ),
                child: Text(
                  '0',
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(fontSize: 14, height: 1, fontWeight: FontWeight.w800, color: c.inkMuted),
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
                Text('Just need a break?', style: TextStyle(fontSize: 12, color: c.subtleText)),
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: cs.primary,
                    minimumSize: const Size(44, 44),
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
