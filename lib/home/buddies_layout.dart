import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/team_streak_service.dart' show TeamStreak;
import '../theme/app_theme.dart';
import 'buddy_scene.dart';
import 'buddy_scene_logic.dart';
import 'dashboard_clock.dart';
import 'scene_colors.dart';

/// How many tents there is room for before the village.
const _campTents = 15;

/// The Buddies tab: the scene behind everything, the header and the headline
/// on it, and the midnight panel with the list (dev/buddies_mountain_spec.md).
class BuddiesLayout extends StatelessWidget {
  const BuddiesLayout({
    super.key,
    required this.header,
    required this.panel,
    required this.loading,
    required this.friends,
    required this.inToday,
    required this.onBreak,
    required this.streaks,
    required this.unread,
    required this.newest,
    required this.ringColors,
    required this.myId,
    this.clock = DateTime.now,
  });

  final Widget header;

  /// What lies on the panel, built under the midnight theme.
  final WidgetBuilder panel;

  /// Nothing loaded and nothing saved: not known yet how many buddies.
  final bool loading;

  /// As the page holds them. Coach Max is never one of [friends].
  final List<Map<String, dynamic>> friends;
  final Set<String> inToday;
  final Set<String> onBreak; // today; a check-in counts before a break
  final Map<String, TeamStreak> streaks; // by buddy id
  final Set<String> unread;
  final Map<String, DateTime> newest; // by friendship id
  final Map<String, Color> ringColors; // by user id
  final String? myId;
  final Clock clock;

  /// The panel's top on the owner's phone (376 wide), in scene units: it goes
  /// with the width as the scene does, so the names always clear it.
  static const _panelTop = 446 * 412 / 376;

  /// The highest a tent reaches, in scene units.
  static const _tentsTop = 330.0;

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
    final buddies = namedBuddies([for (final f in friends) _factsOf(f)], limit: _campTents);
    final stage = loading ? BuddyStage.few : BuddyStage.of(friends.length);
    final tents = <SceneTent>[
      if (!loading && friends.isEmpty) 
        (name: '', lit: ringColors[myId] ?? ringDefault, onBreak: false),
      for (final b in buddies)
        (
          name: b.name,
          lit: inToday.contains(b.id) ? ringColors[b.id] ?? ringDefault : null,
          onBreak: _resting(b.id),
        ),
    ];
    final count = friends.where((f) => inToday.contains(f['id'])).length;

    return Scaffold(
      body: LayoutBuilder(builder: (context, screen) {
        final k = screen.maxWidth / 412;
        return Stack(fit: StackFit.expand, children: [
          BuddyScene(stage: stage, tents: tents, clock: clock),
          SafeArea(
            bottom: false,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              onNightScene(context, header),
              Expanded(
                child: LayoutBuilder(builder: (context, box) {
                  // From here down everything is measured from under the header.
                  final under = screen.maxHeight - box.maxHeight;
                  final top = math.max(0.0, math.min(_panelTop * k - under, box.maxHeight - _minPanel));
                  final room = math.max(0.0, math.min(_tentsTop * k - under, top));
                  return Stack(children: [
                    Positioned(
                      left: _side,
                      right: _side,
                      top: 0,
                      height: top,
                      child: Semantics(
                        container: true,
                        excludeSemantics: true,
                        label: loading
                            ? 'Loading your buddies.'
                            : friends.isEmpty
                                ? 'Your tent is lit. The empty one beside it is for your buddy.'
                                : _spoken(count, buddies.take(5)),
                        // A phone on its side has no room for it; it is still read out.
                        child: loading || friends.isEmpty || room < 40
                            ? const SizedBox.expand()
                            : Align(
                                alignment: Alignment.topLeft,
                                child: SizedBox(
                                  height: room,
                                  child: BuddiesHeadline(count: count, total: friends.length),
                                ),
                              ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      top: top,
                      bottom: 0,
                      child: _Panel(child: Builder(builder: panel)),
                    ),
                  ]);
                }),
              ),
            ]),
          ),
        ]);
      }),
    );
  }

  bool _resting(String id) => onBreak.contains(id) && !inToday.contains(id);

  String _spoken(int count, Iterable<BuddyFacts> named) => [
        '$count of ${friends.length} ${friends.length == 1 ? 'buddy is' : 'buddies are'} in today.',
        for (final b in named)
          '${b.name} is ${inToday.contains(b.id) ? 'in' : _resting(b.id) ? 'on a break today' : 'not in yet'}.',
      ].join(' ');
}

/// "Your buddies today", and under it how many of them are in. What does not
/// fit (very large text, a short screen) is drawn smaller, as on Home.
class BuddiesHeadline extends StatelessWidget {
  const BuddiesHeadline({super.key, required this.count, required this.total});

  final int count, total;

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
            Text('Your buddies today', style: _soft.copyWith(fontSize: 16, height: 30 / 16)),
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

/// The midnight panel. It does not move yet.
class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;

  static const _shape = BorderRadius.vertical(top: Radius.circular(28));

  @override
  Widget build(BuildContext context) => Theme(
        data: midnightTheme(context),
        child: DecoratedBox(
          decoration: const BoxDecoration(
            borderRadius: _shape,
            boxShadow: [BoxShadow(color: SceneColors.glassShadow, offset: Offset(0, -8), blurRadius: 24)],
          ),
          child: Material(
            color: MidnightColors.panel,
            borderRadius: _shape,
            clipBehavior: Clip.antiAlias,
            child: child,
          ),
        ),
      );
}
