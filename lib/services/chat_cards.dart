import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/timezone.dart' as tz;

import '../utils/app_dates.dart';
import 'chat_service.dart' show chatLifetime;

/// Phase 6b-2: the thread's cards and lines (boards 16, 17). Read-only, from
/// rows the client can already see (pair check-ins, my own streak events, our
/// workouts). Nothing is written, nothing is logged.

sealed class ChatCard {
  ChatCard(this.at);

  /// Where it sits in the timeline.
  final DateTime at;
}

/// One person's check-in; the ring shows who was in as of it.
class ChatCheckInCard extends ChatCard {
  ChatCheckInCard(super.at, {required this.mine, required this.meIn, required this.buddyIn});
  final bool mine;
  final bool meIn;
  final bool buddyIn;
}

/// Both checked in the same day, at the later check-in. [streak] only today.
class ChatBothInLine extends ChatCard {
  ChatBothInLine(super.at, {this.streak});
  final int? streak;
}

class ChatStreakEndedLine extends ChatCard {
  ChatStreakEndedLine(super.at, this.lost);
  final int lost;
}

/// The day the pair's streak is exactly 30 and both are in.
class ChatTogetherLine extends ChatCard {
  ChatTogetherLine(super.at);
}

/// A workout invite, placed at the time it was sent.
class ChatInviteCard extends ChatCard {
  ChatInviteCard(
    super.at, {
    required this.id,
    required this.type,
    required this.plannedAt,
    required this.minutes,
    required this.sentByMe,
    required this.accepted,
  });
  final String id;
  final String type;
  final DateTime plannedAt;
  final int minutes;
  final bool sentByMe;
  final bool accepted;
}

/// How long after its time an invite can still be joined, as on the server
/// (accept_workout_invite, im_here, expire_stale_workout_invites).
const _joinWindow = Duration(minutes: 15);

/// The cards for a thread, oldest first. Rows:
/// [checkIns] daily_team_checkins (user_id, check_in_date, check_in_time) of
/// the pair's own streak; [events] my streak_events (lost_streak, created_at)
/// for the pair's team; [workouts] our workouts rows in either direction.
/// [today] is my YYYY-MM-DD; [streak] the pair's current streak.
List<ChatCard> chatCards({
  required String me,
  required String buddyId,
  required DateTime now,
  required String today,
  int? streak,
  List<Map<String, dynamic>> checkIns = const [],
  List<Map<String, dynamic>> events = const [],
  List<Map<String, dynamic>> workouts = const [],
}) {
  final since = now.subtract(chatLifetime);
  bool recent(DateTime t) => t.isAfter(since) && !t.isAfter(now);
  final out = <ChatCard>[];

  final rows = [
    for (final r in checkIns)
      if (r['user_id'] == me || r['user_id'] == buddyId)
        (user: r['user_id'] as String, day: r['check_in_date'] as String, at: DateTime.parse(r['check_in_time'] as String))
  ];
  bool inBy(String user, String day, DateTime at) =>
      rows.any((r) => r.user == user && r.day == day && !r.at.isAfter(at));
  for (final r in rows) {
    if (recent(r.at)) {
      out.add(ChatCheckInCard(r.at,
          mine: r.user == me, meIn: inBy(me, r.day, r.at), buddyIn: inBy(buddyId, r.day, r.at)));
    }
  }
  for (final day in {for (final r in rows) r.day}) {
    DateTime? first(String user) =>
        rows.where((r) => r.user == user && r.day == day).map((r) => r.at).fold<DateTime?>(
            null, (a, b) => a == null || b.isBefore(a) ? b : a);
    final a = first(me), b = first(buddyId);
    if (a == null || b == null) continue;
    final later = a.isAfter(b) ? a : b;
    if (!recent(later)) continue;
    final isToday = day == today;
    out.add(ChatBothInLine(later, streak: isToday ? streak : null));
    if (isToday && streak == 30) out.add(ChatTogetherLine(later));
  }

  for (final e in events) {
    final at = DateTime.parse(e['created_at'] as String);
    if (recent(at)) out.add(ChatStreakEndedLine(at, (e['lost_streak'] as num).toInt()));
  }

  for (final w in workouts) {
    final creator = w['user_id'] as String?, invitee = w['buddy_id'] as String?;
    final pair = (creator == me && invitee == buddyId) || (creator == buddyId && invitee == me);
    final status = w['buddy_status'];
    final planned = DateTime.parse(w['planned_at'] as String);
    // Hidden once declined, cancelled by either side, or too late to join.
    if (!pair ||
        w['status'] != 'scheduled' ||
        (status != 'pending' && status != 'accepted') ||
        w['creator_cancelled'] == true ||
        w['buddy_cancelled'] == true ||
        now.isAfter(planned.add(_joinWindow))) {
      continue;
    }
    out.add(ChatInviteCard(
      DateTime.parse(w['created_at'] as String),
      id: w['id'] as String,
      type: w['workout_type'] as String? ?? 'Workout',
      plannedAt: planned,
      minutes: (w['planned_duration_minutes'] as num?)?.toInt() ?? 30,
      sentByMe: creator == me,
      accepted: status == 'accepted',
    ));
  }

  // Stable: a both-in line stays after the check-in card at the same time.
  final indexed = out.indexed.toList()
    ..sort((x, y) {
      final t = x.$2.at.compareTo(y.$2.at);
      return t != 0 ? t : x.$1.compareTo(y.$1);
    });
  return [for (final e in indexed) e.$2];
}

/// Reads the rows [chatCards] needs. [streakId]/[teamId] null (no shared
/// streak): invites only. Throws on a failed read; the screen keeps what it has.
Future<List<ChatCard>> loadChatCards({
  required String buddyId,
  String? streakId,
  String? teamId,
  required DateTime now,
  tz.Location? zone,
  SupabaseClient? client,
  String? userId,
}) async {
  final db = client ?? Supabase.instance.client;
  final me = userId ?? db.auth.currentUser?.id ?? '';
  // Two days back, so yesterday's both-in line finds the earlier check-in.
  final since = now.subtract(const Duration(hours: 48)).toUtc().toIso8601String();
  final noRows = Future.value(<Map<String, dynamic>>[]);
  final (checkIns, events, streakRows, workouts) = await (
    streakId == null
        ? noRows
        : db
            .from('daily_team_checkins')
            .select('user_id, check_in_date, check_in_time')
            .eq('team_streak_id', streakId)
            .gte('check_in_time', since),
    teamId == null
        ? noRows
        : db
            .from('streak_events')
            .select('lost_streak, created_at')
            .eq('user_id', me)
            .eq('team_id', teamId)
            .gte('created_at', since),
    streakId == null ? noRows : db.from('team_streaks').select('current_streak').eq('id', streakId),
    db
        .from('workouts')
        .select('id, user_id, buddy_id, workout_type, planned_at, planned_duration_minutes, '
            'status, buddy_status, creator_cancelled, buddy_cancelled, created_at')
        .eq('status', 'scheduled')
        .or('and(user_id.eq.$me,buddy_id.eq.$buddyId),and(user_id.eq.$buddyId,buddy_id.eq.$me)'),
  ).wait;
  return chatCards(
    me: me,
    buddyId: buddyId,
    now: now,
    today: localDateString(now, zone: zone),
    streak: streakRows.isEmpty ? null : (streakRows.first['current_streak'] as num?)?.toInt(),
    checkIns: checkIns,
    events: events,
    workouts: workouts,
  );
}
