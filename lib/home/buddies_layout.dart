import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/team_streak_service.dart' show TeamStreak;
import '../theme/app_theme.dart';
import 'buddies_chats.dart';
import 'buddies_panel.dart';
import 'buddies_preview.dart';
import 'buddies_search.dart';
import 'buddies_states.dart';
import 'buddy_painter.dart';
import 'buddy_scene.dart';
import 'buddy_scene_logic.dart';
import 'dashboard_clock.dart';
import 'scene_colors.dart';

/// The Buddies tab: the scene behind everything, the header and the headline
/// on it, and the midnight panel with the list (dev/buddies_mountain_spec.md).
class BuddiesLayout extends StatelessWidget {
  const BuddiesLayout({
    super.key,
    required this.header,
    required this.search,
    required this.row,
    required this.trailing,
    required this.emptyPanel,
    required this.onRefresh,
    required this.loading,
    this.failed = false,
    this.checking = false,
    required this.friends,
    required this.inToday,
    required this.onBreak,
    required this.streaks,
    required this.unread,
    required this.newest,
    required this.ringColors,
    required this.myId,
    this.clock = DateTime.now,
    this.preview = kBuddiesPreview,
  });

  final Widget header;
  final BuddiesSearch search;

  /// The chat row of a buddy ([recent]: one of the 15 of Chats), and what ends
  /// the Chats list. These and [emptyPanel] are built under the midnight theme.
  final Widget Function(BuildContext context, String id, bool recent) row;
  final List<Widget> Function(BuildContext context) trailing;

  /// The panel with no buddies, or none known yet. It stands still.
  final WidgetBuilder emptyPanel;
  final RefreshCallback onRefresh;

  /// Nothing loaded and nothing saved: not known yet how many buddies.
  final bool loading;

  /// The same, and the load failed.
  final bool failed;

  /// A load runs. Said only while [inToday] is not known.
  final bool checking;

  /// As the page holds them. Coach Max is never one of [friends].
  final List<Map<String, dynamic>> friends;

  /// Null while it is not known who is in: then no headline and no tents.
  final Set<String>? inToday;
  final Set<String> onBreak; // today; a check-in counts before a break
  final Map<String, TeamStreak> streaks; // by buddy id
  final Set<String> unread;
  final Map<String, DateTime> newest; // by friendship id
  final Map<String, Color> ringColors; // by user id
  final String? myId;
  final Clock clock;
  final bool preview;

  /// The panel's top on the owner's phone (376 wide), in scene units: it goes
  /// with the width as the scene does, so the names always clear it.
  static const _panelTop = 446 * 412 / 376;

  /// The highest a tent, a house or a star reaches, in scene units.
  static double _topOf(BuddyStage stage) => switch (stage) {
        BuddyStage.none || BuddyStage.few || BuddyStage.camp => 330,
        BuddyStage.village => 320,
        BuddyStage.stars || BuddyStage.milkyWay => 287,
      };

  /// A short or wide screen covers some of the scene to keep this much list.
  static const _minPanel = 200.0;

  static const _side = 24.0;

  BuddyFacts _factsOf(Map<String, dynamic> f) {
    final id = f['id'] as String;
    final s = streaks[id];
    return (
      id: id,
      name: f['display_name'] as String? ?? 'Buddy',
      starred: s?.isFavorite ?? false,
      unread: unread.contains(id),
      lastMessage: newest[f['friendship_id']],
      lastTogether: s?.lastWorkoutDate ?? s?.lastInteractionAt,
      streak: s?.currentStreak ?? 0,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ringDefault = AppColors.of(context).avatarRing;
    final all = [for (final f in friends) _factsOf(f)];
    final named = namedBuddies(all);
    final first = {for (final b in named) b.id};
    // Everybody else in a fixed order, so that no message and no streak moves
    // a house or a star.
    final rest = [for (final b in all) if (!first.contains(b.id)) b]..sort((a, b) => a.id.compareTo(b.id));
    final buddies = <SceneBuddy>[
      if (!loading && !failed && friends.isEmpty)
        (name: '', lit: ringColors[myId] ?? ringDefault, onBreak: false),
      if (inToday case final inToday?)
        for (final b in named.followedBy(rest))
          (
            name: b.name,
            lit: inToday.contains(b.id) ? ringColors[b.id] ?? ringDefault : null,
            onBreak: onBreak.contains(b.id) && !inToday.contains(b.id),
          ),
    ];
    if (!preview) return _page(context, all, buddies, friends.length);
    return BuddiesPreview(
      builder: (context, madeUp, title, next) =>
          _page(context, all, madeUp ?? buddies, madeUp?.length ?? friends.length, title: title, onTap: next),
    );
  }

  /// [title] and [onTap] are for the preview only.
  Widget _page(BuildContext context, List<BuddyFacts> all, List<SceneBuddy> buddies, int total,
      {String? title, VoidCallback? onTap}) {
    final unknown = (loading || failed) && total == 0;
    final unsure = inToday == null && all.isNotEmpty && title == null;
    final stage = unknown || unsure ? BuddyStage.few : BuddyStage.of(total);
    final count = total == 0 ? 0 : buddies.where((b) => b.lit != null).length;

    return Scaffold(
      body: LayoutBuilder(builder: (context, shown) {
        final media = MediaQuery.of(context);
        // The shell makes its tabs shorter for the keyboard. Nothing here moves
        // for it, or the panel would lose its place and the field its focus:
        // the keyboard lies over the page, and the list ends above it.
        final screen = shown.copyWith(maxHeight: math.max(shown.maxHeight, media.size.height));
        final keyboard = screen.maxHeight - shown.maxHeight;
        final k = screen.maxWidth / 412;
        final page = Stack(fit: StackFit.expand, children: [
          BuddyScene(stage: stage, buddies: buddies, clock: clock),
          SafeArea(
            bottom: false,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              onNightScene(context, header),
              Expanded(
                child: LayoutBuilder(builder: (context, box) {
                  // From here down everything is measured from under the header.
                  final under = screen.maxHeight - box.maxHeight;
                  final top = math.max(0.0, math.min(_panelTop * k - under, box.maxHeight - _minPanel));
                  final room = math.max(0.0, math.min(_topOf(stage) * k - under, top));
                  final moves = all.isNotEmpty && top > 0;
                  return BuddiesPanel(
                    key: ValueKey(moves),
                    top: top,
                    height: box.maxHeight,
                    moves: moves,
                    search: search,
                    onRefresh: onRefresh,
                    builder: (context, list, open) => all.isEmpty
                        ? emptyPanel(context)
                        : BuddiesChats(
                            buddies: all,
                            usernames: {
                              for (final f in friends) f['id'] as String: f['username'] as String?,
                            },
                            search: search,
                            open: open,
                            row: row,
                            trailing: trailing,
                            controller: list,
                          ),
                    headline: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: _side),
                      child: Semantics(
                        container: true,
                        excludeSemantics: true,
                        button: onTap != null,
                        onTap: onTap,
                        label: [
                          ?title,
                          unknown
                              ? (failed ? '' : 'Loading your buddies.') // the panel says why
                              : total == 0
                                  ? 'Your tent is lit. The empty one beside it is for your buddy.'
                                  : unsure
                                      ? '${checking ? 'Checking' : 'Could not check'} who is in today.'
                                      : _spoken(count, total, buddies.take(5)),
                        ].join('. '),
                        // A phone on its side has no room for it; it is still read out.
                        child: (title == null && total == 0 && !loading) || unsure || room < 40
                            ? const SizedBox.expand()
                            : Align(
                                alignment: Alignment.topLeft,
                                child: SizedBox(
                                  height: room,
                                  child: GestureDetector(
                                    onTap: onTap,
                                    child: unknown
                                        ? const BuddiesHeadlineSkeleton()
                                        : BuddiesHeadline(
                                            count: count, total: total, title: title ?? 'Your buddies today'),
                                  ),
                                ),
                              ),
                      ),
                    ),
                  );
                }),
              ),
            ]),
          ),
        ]);
        return MediaQuery(
          data: media.copyWith(
            padding: media.padding.copyWith(bottom: math.max(media.padding.bottom, keyboard)),
          ),
          child: OverflowBox(
            alignment: Alignment.topCenter,
            minHeight: screen.maxHeight,
            maxHeight: screen.maxHeight,
            child: page,
          ),
        );
      }),
    );
  }

  static String _spoken(int count, int total, Iterable<SceneBuddy> named) => [
        '$count of $total ${total == 1 ? 'buddy is' : 'buddies are'} in today.',
        for (final b in named)
          '${b.name} is ${b.lit != null ? 'in' : b.onBreak ? 'on a break today' : 'not in yet'}.',
      ].join(' ');
}

/// "Your buddies today", and under it how many of them are in. What does not
/// fit (very large text, a short screen) is drawn smaller, as on Home.
class BuddiesHeadline extends StatelessWidget {
  const BuddiesHeadline({super.key, required this.count, required this.total, required this.title});

  final int count, total;
  final String title;

  static const _soft = TextStyle(
    color: SceneColors.softText,
    shadows: SceneColors.textHalo,
    fontWeight: FontWeight.w500,
  );

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.topLeft,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // The number starts 30 below the first line at normal text size.
            Text(title, style: _soft.copyWith(fontSize: 16, height: 30 / 16)),
            Text.rich(TextSpan(children: [
              TextSpan(
                text: '$count',
                style: const TextStyle(
                  color: SceneColors.cream,
                  shadows: SceneColors.textHalo,
                  fontSize: 72,
                  height: 1,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -3,
                ),
              ),
              TextSpan(text: ' of $total ${total == 1 ? 'is' : 'are'} in', style: _soft.copyWith(fontSize: 22)),
            ])),
          ],
        ),
      );
}
