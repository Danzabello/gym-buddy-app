import 'package:flutter/material.dart';

import '../widgets/buddy_chat_row.dart' show UnreadDot;
import 'buddy_scene_logic.dart';
import 'scene_colors.dart';

/// The two lists on the Buddies panel: Chats, the 15 most recent and then
/// [trailing], and Unread, everybody with an unread message.
class BuddiesChats extends StatelessWidget {
  const BuddiesChats({
    super.key,
    required this.buddies,
    required this.row,
    required this.trailing,
    this.controller,
  });

  final List<BuddyFacts> buddies;
  final Widget Function(BuildContext context, String id) row;

  /// Coach Max and the invite, at the end of Chats.
  final List<Widget> Function(BuildContext context) trailing;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final unread = [for (final b in buddies) if (b.unread) b];
    return DefaultTabController(
      length: 2,
      animationDuration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : null,
      child: Column(children: [
        _tabs(unread.isNotEmpty),
        Expanded(
          child: Builder(builder: (context) {
            final tab = DefaultTabController.of(context);
            return ListenableBuilder(
              listenable: tab,
              builder: (context, _) => tab.index == 0
                  ? _list(context, recentBuddies(buddies), trailing(context))
                  : _list(context, recentBuddies(unread, limit: unread.length),
                      [if (unread.isEmpty) const _NothingUnread()]),
            );
          }),
        ),
      ]),
    );
  }

  Widget _list(BuildContext context, List<BuddyFacts> buddies, List<Widget> last) => ListView.builder(
        controller: controller,
        // Also with one row: it is what a drag moves the panel by.
        physics: const AlwaysScrollableScrollPhysics(),
        // The nav bar floats over the page; the shell counts it in the padding.
        padding: EdgeInsets.only(top: 8, bottom: 16 + MediaQuery.paddingOf(context).bottom),
        itemCount: buddies.length + last.length,
        itemBuilder: (context, i) =>
            i < buddies.length ? row(context, buddies[i].id) : last[i - buddies.length],
      );

  Widget _tabs(bool unread) => Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.all(4),
        decoration: const BoxDecoration(
          color: MidnightColors.track,
          borderRadius: BorderRadius.all(Radius.circular(24)),
        ),
        child: TabBar(
          onTap: (_) {
            if (controller?.hasClients ?? false) controller!.jumpTo(0);
          },
          indicator: const BoxDecoration(color: MidnightColors.text, borderRadius: _round),
          indicatorSize: TabBarIndicatorSize.tab,
          indicatorWeight: 0,
          dividerHeight: 0,
          splashBorderRadius: _round,
          labelPadding: const EdgeInsets.symmetric(horizontal: 8),
          labelColor: SceneColors.onButton,
          unselectedLabelColor: MidnightColors.rowMuted,
          labelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          unselectedLabelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          tabs: [
            const Tab(height: 48, child: FittedBox(fit: BoxFit.scaleDown, child: Text('Chats'))),
            Tab(
              height: 48,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(children: [
                  const Text('Unread'),
                  if (unread) ...[
                    const SizedBox(width: 6),
                    const UnreadDot(color: MidnightColors.unread),
                  ],
                ]),
              ),
            ),
          ],
        ),
      );

  static const _round = BorderRadius.all(Radius.circular(20));
}

class _NothingUnread extends StatelessWidget {
  const _NothingUnread();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.fromLTRB(32, 24, 32, 0),
        child: Text(
          'No unread messages.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 16, color: MidnightColors.rowMuted),
        ),
      );
}
