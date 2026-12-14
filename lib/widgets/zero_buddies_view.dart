import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import 'app_header.dart';
import 'buddy_chat_row.dart' show CoachMaxStillAvatar;
import 'pair_ring.dart';
import 'user_avatar.dart';

/// The Buddies tab with no accepted buddy (board 14, chat flag on). Coach Max
/// is not a buddy: he gets the note at the bottom and no list row. Always
/// scrollable, so pull-to-refresh works and the largest text fits.
class ZeroBuddiesView extends StatelessWidget {
  const ZeroBuddiesView({
    super.key,
    required this.requests,
    required this.onInvite,
    required this.onAddBuddies,
  });

  /// Buddy requests waiting for the user; their row hides at 0.
  final int requests;

  /// Shares an invite link.
  final VoidCallback onInvite;

  /// Opens the Add buddies page: username search and requests.
  final VoidCallback onAddBuddies;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final ink = Theme.of(context).colorScheme.onSurface;
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(18));
    final outlined = OutlinedButton.styleFrom(
      minimumSize: const Size.fromHeight(48),
      foregroundColor: ink,
      side: BorderSide(color: c.cardBorder),
      shape: shape,
      textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
    );
    // The nav bar floats over the body, as in the buddies list.
    final padding = EdgeInsets.fromLTRB(32, 12, 32, 20 + 62 + MediaQuery.paddingOf(context).bottom);

    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: padding,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: (box.maxHeight - padding.vertical).clamp(0, double.infinity),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 14,
            children: [
              const _HalfRing(),
              Text(
                'A streak needs two.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 26, fontWeight: FontWeight.w900, color: ink),
              ),
              ConstrainedBox(
                // About 30 characters, at any text size.
                constraints: BoxConstraints(maxWidth: MediaQuery.textScalerOf(context).scale(15) * 17),
                child: Text(
                  "Add a buddy to start a streak together and chat. Messages disappear 24 hours after they're sent.",
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15, height: 1.4, color: c.subtleText),
                ),
              ),
              if (requests > 0)
                OutlinedButton(
                  onPressed: onAddBuddies,
                  style: outlined.copyWith(backgroundColor: WidgetStatePropertyAll(c.cardBackground)),
                  child: Row(children: [
                    Expanded(child: Text('$requests buddy ${requests == 1 ? 'request' : 'requests'} waiting')),
                    Icon(Icons.chevron_right, size: 20, color: c.subtleText),
                  ]),
                ),
              FilledButton(
                onPressed: onInvite,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                  backgroundColor: c.streakOrange,
                  foregroundColor: c.readableForeground(c.streakOrange),
                  shape: shape,
                  textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                ),
                child: const Text('Invite a buddy', textAlign: TextAlign.center),
              ),
              OutlinedButton(
                onPressed: onAddBuddies,
                style: outlined,
                child: const Text('Find by username', textAlign: TextAlign.center),
              ),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: c.cardBackground,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Row(children: [
                  ExcludeSemantics(
                    child: MediaQuery.withNoTextScaling(child: const CoachMaxStillAvatar()),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text.rich(
                      TextSpan(children: [
                        TextSpan(
                          text: 'Coach Max',
                          style: TextStyle(fontWeight: FontWeight.w700, color: ink),
                        ),
                        const TextSpan(text: ' (AI coach) is your streak partner until a buddy joins.'),
                      ]),
                      style: TextStyle(fontSize: 12, color: c.subtleText),
                    ),
                  ),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The user's half of the ring around their avatar; the buddy half is a ghost.
class _HalfRing extends StatelessWidget {
  const _HalfRing();

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Stack(
      alignment: Alignment.center,
      children: [
        PairRing(
          size: 168,
          meColor: c.avatarRing,
          buddyColor: c.inkMuted,
          meIn: true,
          buddyIn: false,
          semanticLabel: 'Your half of the ring. The other half is for your buddy.',
        ),
        ExcludeSemantics(
          child: Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              color: c.claySurface,
              shape: BoxShape.circle,
              border: Border.all(color: c.cardBorder, width: 2),
            ),
            // The avatar the header already loaded. No scope in a bare test.
            child: ClipOval(
              child: MediaQuery.withNoTextScaling(
                child: ValueListenableBuilder<String?>(
                  valueListenable: AppHeaderScope.maybeOf(context)?.avatarId ?? const AlwaysStoppedAnimation(null),
                  builder: (_, id, _) => UserAvatar(avatarId: id ?? 'lion', size: 80, bare: true),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
