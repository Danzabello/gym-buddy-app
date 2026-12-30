import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/coin_service.dart';
import '../services/handshake_service.dart';
import '../services/team_streak_service.dart';
import '../services/workout_service.dart';
import '../widgets/completed_workouts_section.dart';
import 'finish_flow.dart';
import '../widgets/workout_schedule_card.dart';

typedef Unsubscribe = void Function();

/// One private 'workouts' channel shared by every open schedule page (the
/// join policy is for that exact topic, so it can only be joined once).
class WorkoutsFeed {
  static final _listeners = <VoidCallback>{};
  static RealtimeChannel? _channel;

  static Unsubscribe listen(VoidCallback onChange) {
    final client = Supabase.instance.client;
    _listeners.add(onChange);
    _channel ??= client
        .channel('workouts', opts: const RealtimeChannelConfig(private: true))
        .onPostgresChanges(
            event: PostgresChangeEvent.all,
            schema: 'public',
            table: 'workouts',
            callback: (_) {
              for (final l in [..._listeners]) {
                l();
              }
            })
        .subscribe();
    return () {
      _listeners.remove(onChange);
      if (_listeners.isEmpty && _channel != null) {
        client.removeChannel(_channel!);
        _channel = null;
      }
    };
  }
}

/// Everything the schedule pages need from the outside world, so tests can
/// hand them fakes.
class ScheduleDeps {
  final HandshakeService svc;
  final Unsubscribe Function(VoidCallback onChange) listen;
  final Future<Person> Function() loadMe;

  /// My longest streak that I have not checked in for today, for the card's
  /// "keeps it alive" line; 0 when there is none.
  final Future<int> Function() loadStreak;

  /// My streak with each buddy, by their user id (Coach Max and group teams
  /// left out). Read when the workout page opens, before any finish.
  final Future<Map<String, PairStreak>> Function()? loadPairStreaks;

  /// Every active streak's count by streak id, read when the workout page
  /// opens: the solo celebration's flame ticks up from it.
  final Future<Map<String, int>> Function()? loadStreaksById;

  /// Ids of my open workouts (scheduled or running), earliest first.
  final Future<List<String>> Function() listIds;

  /// The "Recent completed workouts" section at the bottom of the list.
  final Widget Function(int refreshTrigger) completed;

  /// What happens after a finish succeeds (celebration, streak sheet, ...).
  final FinishHooks? finishHooks;

  const ScheduleDeps({
    required this.svc,
    required this.listen,
    required this.loadMe,
    required this.loadStreak,
    this.loadPairStreaks,
    this.loadStreaksById,
    required this.listIds,
    required this.completed,
    this.finishHooks,
  });

  factory ScheduleDeps.live() {
    final client = Supabase.instance.client;
    // The three loaders below run together at page open: one read for all,
    // dropped once it lands so a later call reads afresh.
    Future<List<TeamStreak>>? streaks;
    Future<List<TeamStreak>> allStreaks() => streaks ??=
        TeamStreakService().getAllUserStreaks().whenComplete(() => streaks = null);
    return ScheduleDeps(
      svc: HandshakeService(),
      listen: WorkoutsFeed.listen,
      completed: (t) => CompletedWorkoutsSection(refreshTrigger: t),
      loadMe: () async {
        final uid = client.auth.currentUser!.id;
        final row = await client
            .from('user_profiles').select('display_name, avatar_id').eq('id', uid).single();
        final hex = (await CoinService().getEquippedColorHexForUsers([uid]))[uid];
        return Person(
            name: row['display_name'] as String?,
            avatarId: row['avatar_id'] as String?,
            ring: ringFromHex(hex));
      },
      loadStreak: () async {
        final me = client.auth.currentUser!.id;
        return (await allStreaks())
            .where((s) => !s.todayCheckIns.any((c) => c.userId == me))
            .fold<int>(0, (m, s) => s.currentStreak > m ? s.currentStreak : m);
      },
      loadPairStreaks: () async {
        final me = client.auth.currentUser!.id;
        return {
          for (final s in await allStreaks())
            if (!s.isCoachMaxTeam && s.members.length == 2)
              for (final m in s.members)
                if (m.userId != me) m.userId: (streakId: s.id, streak: s.currentStreak),
        };
      },
      loadStreaksById: () async =>
          {for (final s in await allStreaks()) s.id: s.currentStreak},
      listIds: () => WorkoutService().listOpenWorkoutIds(),
    );
  }
}
