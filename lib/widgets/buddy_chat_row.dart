import 'package:flutter/material.dart';

import '../home/scene_colors.dart';
import '../theme/app_theme.dart';
import 'ai_disclosure_tag.dart';
import 'avatars/animated_coach_max.dart';
import 'avatars/coach_max_circle.dart';
import 'pair_ring.dart';

/// What the ring says aloud (D50): the streak, then where each half stands.
String pairRingLabel(String name, int? streak, {required bool meIn, required bool buddyIn}) {
  final days = streak == null ? '' : 'Streak $streak ${streak == 1 ? 'day' : 'days'}. ';
  final state = switch ((meIn, buddyIn)) {
    (true, true) => "You're both in.",
    (true, false) => "You're in. $name hasn't checked in yet.",
    (false, true) => "You haven't checked in yet. $name is in.",
    (false, false) => "Neither of you has checked in yet.",
  };
  return '$days$state';
}

/// The card of a row on the Buddies panel: 64 high, more only for large text.
/// [wash] is the ring colour that fades out over it from the left.
class _RowCard extends StatelessWidget {
  const _RowCard({required this.children, this.wash});

  final List<Widget> children;
  final Color? wash;

  static const _round = BorderRadius.all(Radius.circular(20));

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        decoration: const BoxDecoration(color: MidnightColors.row, borderRadius: _round),
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          // 10 above and below: the ring is 44.
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: _round,
            gradient: wash == null
                ? null
                : LinearGradient(
                    colors: [wash!.withAlpha(0x33), wash!.withAlpha(0)],
                    stops: const [0, .6],
                  ),
          ),
          child: Row(children: children),
        ),
      );
}

// Name and hint together are lower than the ring, also with the chip.
const _nameStyle =
    TextStyle(fontSize: 16, height: 20 / 16, fontWeight: FontWeight.w700, color: MidnightColors.text);
const _hintStyle = TextStyle(fontSize: 12, height: 16 / 12, color: MidnightColors.rowMuted);

/// One buddy in the chat list: still avatar, name, unread dot, one hint line,
/// the at-risk chip and the PairRing. Read aloud as one item.
class BuddyChatRow extends StatelessWidget {
  const BuddyChatRow({
    super.key,
    required this.name,
    required this.avatar,
    required this.streak,
    required this.meIn,
    required this.buddyIn,
    required this.meColor,
    required this.buddyColor,
    required this.unread,
    required this.atRisk,
    this.onBreak = false,
    this.recent = true,
    this.onTap,
    this.onLongPress,
  });

  final String name;
  final Widget avatar;

  /// Null while the shared streak is unknown: the ring shows no number.
  final int? streak;

  /// Null while it is not known who is in today: no ring then.
  final bool? meIn;
  final bool? buddyIn;
  final Color meColor;
  final Color buddyColor;
  final bool unread;
  final bool atRisk;
  final bool onBreak;

  /// False for a search result outside the 15 of Chats: the hint says so, and
  /// takes the place of the at-risk chip.
  final bool recent;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final cs = Theme.of(context).colorScheme;
    final ring = switch ((meIn, buddyIn)) {
      (final meIn?, final buddyIn?) => PairRing(
          size: 44,
          meColor: meColor,
          buddyColor: buddyColor,
          meIn: meIn,
          buddyIn: buddyIn,
          streak: streak,
          semanticLabel: pairRingLabel(name, streak, meIn: meIn, buddyIn: buddyIn),
        ),
      _ => null,
    };
    final hint = unread
        ? 'New message'
        : recent
            ? 'Tap to chat'
            : 'Not in your recent 15 · tap to chat';
    final atRisk = this.atRisk && recent;
    final chipFill = c.tint(c.warn);

    return Semantics(
      container: true,
      button: onTap != null,
      excludeSemantics: true,
      label: [
        '$name.',
        ?ring?.semanticLabel,
        if (onBreak) 'On break.',
        if (atRisk) 'Streak at risk.',
        '$hint.',
      ].join(' '),
      onTap: onTap,
      onLongPress: onLongPress,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onLongPress,
        child: _RowCard(
          wash: buddyColor,
          children: [
            avatar,
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Flexible(
                      child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _nameStyle),
                    ),
                    if (onBreak) ...[
                      const SizedBox(width: 4),
                      Icon(Icons.shield, size: 12, color: cs.primary),
                    ],
                    if (unread) ...[
                      const SizedBox(width: 6),
                      UnreadDot(color: c.successGreen),
                    ],
                  ]),
                  const SizedBox(height: 3),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(hint, style: _hintStyle),
                      if (atRisk)
                        Container(
                          key: const ValueKey('atRiskChip'),
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: chipFill,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: c.warn, width: 0.5),
                          ),
                          child: Text('Streak at risk',
                              style: TextStyle(
                                  fontSize: 11,
                                  height: 13 / 11,
                                  fontWeight: FontWeight.w700,
                                  color: c.readableForeground(chipFill))),
                        ),
                    ],
                  ),
                ],
              ),
            ),
            if (ring != null) ...[const SizedBox(width: 8), ring],
          ],
        ),
      ),
    );
  }
}

/// D32/D39: the small emerald "unread" dot, spoken "Unread messages".
class UnreadDot extends StatelessWidget {
  const UnreadDot({super.key, required this.color, this.border});

  final Color color;
  final Color? border;

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Unread messages',
        child: Container(
          key: const ValueKey('unreadDot'),
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            border: border == null ? null : Border.all(color: border!, width: 1.5),
          ),
        ),
      );
}

/// Coach Max's still 40 px avatar: his glow circle and AI tag.
class CoachMaxStillAvatar extends StatelessWidget {
  const CoachMaxStillAvatar({super.key});

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: 40,
        child: Stack(clipBehavior: Clip.none, children: [
          Container(
            width: 40,
            height: 40,
            clipBehavior: Clip.antiAlias,
            decoration: coachMaxCircleDecoration(context),
            foregroundDecoration: coachMaxRingDecoration(context, 40),
            child: const Center(child: AnimatedCoachMax(size: 40, animate: false)),
          ),
          const Positioned(bottom: -2, right: -8, child: AiCornerBadge(scale: 0.85)),
        ]),
      );
}

/// Coach Max, pinned last: his glow circle and AI tag as elsewhere in the app,
/// no ring, no wash and no dot. There is no chat with him (story M4).
class CoachMaxChatRow extends StatelessWidget {
  const CoachMaxChatRow({super.key, this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: onTap != null,
      excludeSemantics: true,
      label: 'Coach Max. AI coach, always on.',
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: const _RowCard(
          children: [
            CoachMaxStillAvatar(),
            SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Coach Max', maxLines: 1, overflow: TextOverflow.ellipsis, style: _nameStyle),
                SizedBox(height: 3),
                Text('AI coach · always on', style: _hintStyle),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}
