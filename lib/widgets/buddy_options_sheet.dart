import 'dart:async';

import 'package:flutter/material.dart';

import '../home/scene_colors.dart';
import '../theme/app_theme.dart';
import '../utils/run_once.dart';
import 'midnight_dialog.dart';
import 'midnight_sheet.dart';

/// What holding a buddy's row brings up (dev/buddies_mountain_spec.md): who it
/// is, and what you can do together. Each action closes the sheet first.
Future<void> showBuddyOptions(
  BuildContext context, {
  required String name,
  required Widget avatar,

  /// Null while the shared streak is unknown: then only the name is there.
  required int? streak,

  /// Null hides it: chat is off.
  required FutureOr<void> Function()? onMessage,
  required FutureOr<void> Function() onInvite,
  required FutureOr<void> Function() onProfile,
  required FutureOr<void> Function() onRemove,
}) {
  return showMidnightSheet<void>(
    context,
    _BuddyOptions(
      name: name,
      avatar: avatar,
      streak: streak,
      actions: [
        if (onMessage != null) (Icons.chat_bubble_outline, 'Message', 'Open your chat', onMessage),
        (Icons.fitness_center_outlined, 'Invite to workout', 'Schedule a session together', onInvite),
        (Icons.person_outline, 'View profile', 'Stats, achievements & history', onProfile),
        (Icons.person_remove_outlined, _remove, 'Deletes your shared streak', onRemove),
      ],
    ),
  );
}

const _remove = 'Remove buddy';

class _BuddyOptions extends StatefulWidget {
  const _BuddyOptions({required this.name, required this.avatar, required this.streak, required this.actions});

  final String name;
  final Widget avatar;
  final int? streak;
  final List<(IconData, String, String, FutureOr<void> Function())> actions;

  @override
  State<_BuddyOptions> createState() => _BuddyOptionsState();
}

class _BuddyOptionsState extends State<_BuddyOptions> {
  // Every action closes the sheet, so one tap per sheet.
  final _once = RunOnce();

  @override
  void dispose() {
    _once.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(mainAxisSize: MainAxisSize.min, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
          child: MergeSemantics(
            child: Row(children: [
              ExcludeSemantics(child: widget.avatar),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    widget.name,
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: MidnightColors.text),
                  ),
                  if (widget.streak case final days?)
                    Text('$days day streak', style: const TextStyle(fontSize: 14, color: MidnightColors.muted)),
                ]),
              ),
            ]),
          ),
        ),
        for (final (icon, title, line, act) in widget.actions)
          MidnightRow(
            icon: icon,
            title: title,
            line: line,
            danger: title == _remove,
            onTap: () => _once.latch(() {
              Navigator.pop(context);
              return act();
            }),
          ),
      ]);
}

/// "Remove Buddy?", with what goes with them.
Future<bool> confirmRemoveBuddy(BuildContext context, String name) => confirmOnMidnight(
      context,
      icon: Icons.warning_amber_rounded,
      title: 'Remove Buddy?',
      question: 'Are you sure you want to remove $name?',
      confirm: 'Remove',
      details: const _RemoveDetails(),
    );

class _RemoveDetails extends StatelessWidget {
  const _RemoveDetails();

  @override
  Widget build(BuildContext context) {
    final danger = AppColors.of(context).danger;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: danger.withValues(alpha: .08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: danger.withValues(alpha: .2), width: .5),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 6, children: [
        for (final (icon, text) in const [
          (Icons.info_outline, 'This will:'),
          (Icons.timeline, 'Delete your shared streak'),
          (Icons.person_remove, 'Remove them from buddies'),
          (Icons.history, 'Delete workout history'),
        ])
          Row(children: [
            Icon(icon, size: 15, color: danger),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: icon == Icons.info_outline
                    ? const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: MidnightColors.text)
                    : TextStyle(fontSize: 12, color: danger),
              ),
            ),
          ]),
      ]),
    );
  }
}
