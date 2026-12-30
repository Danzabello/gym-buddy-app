import 'dart:async';

import 'package:flutter/material.dart';

import '../home/scene_colors.dart';
import '../theme/app_theme.dart';
import '../utils/run_once.dart';
import 'midnight_dialog.dart';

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
  final theme = midnightTheme(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: MidnightColors.panel,
    barrierColor: MidnightColors.scrim,
    clipBehavior: Clip.antiAlias,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    sheetAnimationStyle: MediaQuery.disableAnimationsOf(context) ? AnimationStyle.noAnimation : null,
    builder: (_) => Theme(
      data: theme,
      child: _BuddyOptions(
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
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: EdgeInsets.only(top: 12, bottom: 16 + MediaQuery.paddingOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(color: MidnightColors.muted, borderRadius: BorderRadius.circular(2)),
          ),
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
          for (final action in widget.actions) _row(context, action),
        ]),
      );

  Widget _row(BuildContext context, (IconData, String, String, FutureOr<void> Function()) action) {
    final (icon, title, line, act) = action;
    final danger = title == _remove ? AppColors.of(context).danger : null;
    void tap() => _once.latch(() {
          Navigator.pop(context);
          return act();
        });
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: true,
      label: '$title. $line.',
      onTap: tap,
      child: InkWell(
        onTap: tap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Row(children: [
            Icon(icon, size: 24, color: danger ?? MidnightColors.muted),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title,
                    style: TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w700, color: danger ?? MidnightColors.text)),
                Text(line, style: const TextStyle(fontSize: 12, color: MidnightColors.muted)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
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
