import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../widgets/buddy_chat_row.dart' show UnreadDot;
import 'buddies_search.dart';
import 'buddy_scene_logic.dart';
import 'scene_colors.dart';

/// The two lists on the Buddies panel: Chats, the 15 most recent and then
/// [trailing], and Unread, everybody with an unread message. While something is
/// searched for, whoever matches lies there instead, whichever tab is on.
class BuddiesChats extends StatelessWidget {
  const BuddiesChats({
    super.key,
    required this.buddies,
    required this.usernames,
    required this.search,
    required this.open,
    required this.row,
    required this.trailing,
    this.controller,
  });

  final List<BuddyFacts> buddies;
  final Map<String, String?> usernames; // by buddy id
  final BuddiesSearch search;

  /// How far the panel is open: the search field is there only then.
  final ValueListenable<double> open;

  /// [recent] is false for a result outside the 15 of Chats.
  final Widget Function(BuildContext context, String id, bool recent) row;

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
        ValueListenableBuilder(
          valueListenable: open,
          builder: (_, open, field) => open == 0
              ? const SizedBox.shrink()
              : ClipRect(child: Align(alignment: Alignment.bottomCenter, heightFactor: open, child: field)),
          child: BuddiesSearchField(search: search, total: buddies.length, onChanged: _toTop),
        ),
        Expanded(
          child: Builder(builder: (context) {
            final tab = DefaultTabController.of(context);
            return ListenableBuilder(
              listenable: Listenable.merge([tab, search.text]),
              builder: (context, _) {
                final recent = recentBuddies(buddies);
                final found = searchBuddies(buddies, usernames, search.text.text);
                if (found != null) {
                  return _list(context, found, [if (found.isEmpty) const _Nothing('No buddy with that name.')],
                      recent: {for (final b in recent) b.id});
                }
                return tab.index == 0
                    ? _list(context, recent, trailing(context))
                    : _list(context, recentBuddies(unread, limit: unread.length),
                        [if (unread.isEmpty) const _Nothing('No unread messages.')]);
              },
            );
          }),
        ),
      ]),
    );
  }

  void _toTop() {
    if (controller?.hasClients ?? false) controller!.jumpTo(0);
  }

  Widget _list(BuildContext context, List<BuddyFacts> buddies, List<Widget> last, {Set<String>? recent}) =>
      ListView.builder(
        controller: controller,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        // Also with one row: it is what a drag moves the panel by.
        physics: const AlwaysScrollableScrollPhysics(),
        // The nav bar floats over the page; the shell counts it in the padding.
        padding: EdgeInsets.only(top: 8, bottom: 16 + MediaQuery.paddingOf(context).bottom),
        itemCount: buddies.length + last.length,
        itemBuilder: (context, i) => i < buddies.length
            ? row(context, buddies[i].id, recent?.contains(buddies[i].id) ?? true)
            : last[i - buddies.length],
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
            // A tab shows its own list, so it ends a search.
            search.clear();
            _toTop();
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

class _Nothing extends StatelessWidget {
  const _Nothing(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(32, 24, 32, 0),
        // Said when it appears, as nobody moves to it while typing.
        child: Semantics(
          liveRegion: true,
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, color: MidnightColors.rowMuted),
          ),
        ),
      );
}
