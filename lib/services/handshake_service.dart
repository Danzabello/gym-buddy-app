import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'dashboard_refresh.dart';

/// Client side of the server-driven workout handshake. The server decides the
/// state (get_workout_card); every action is one RPC and the answer is the
/// truth. No workouts column is written from here.

typedef Rpc = Future<dynamic> Function(String fn, Map<String, dynamic> params);

Future<dynamic> _supabaseRpc(String fn, Map<String, dynamic> params) =>
    Supabase.instance.client.rpc(fn, params: params);

/// A server error code (RAISE EXCEPTION 'code') plus its DETAIL, if any.
class HandshakeError implements Exception {
  final String code;
  final String? detail;
  const HandshakeError(this.code, [this.detail]);

  factory HandshakeError.from(Object e) {
    if (e is HandshakeError) return e;
    if (e is PostgrestException) {
      final m = e.message.trim();
      final code = _messages.keys.firstWhere(m.contains, orElse: () => m);
      return HandshakeError(code, e.details?.toString());
    }
    return const HandshakeError('unknown');
  }

  /// Seconds left for nudge_too_soon (the DETAIL), else null.
  int? get secondsLeft => int.tryParse(detail ?? '');

  String message({String? name}) {
    switch (code) {
      case 'nudge_too_soon':
        final s = secondsLeft;
        return s == null
            ? 'You nudged a moment ago. Try again soon.'
            : 'You can nudge again in ${clockText(Duration(seconds: s))}.';
      case 'invite_cap_reached':
        // The cap counts the sender's own open invites, not the buddy's.
        return 'You have too many invites waiting. Try again later.';
      default:
        return _messages[code] ?? 'Something went wrong. Try again.';
    }
  }
}

const _messages = <String, String>{
  'not_authenticated': 'Please sign in again.',
  'not_found': 'That workout is no longer there.',
  'not_participant': 'That workout is not yours.',
  'not_invitee': 'Only the invited person can do that.',
  'not_creator': 'Only the person who planned it can do that.',
  'wrong_state': 'This workout just changed. Showing the latest.',
  'window_closed': 'The time for this workout has passed.',
  'too_early': 'It is too early for that.',
  'already_in_workout': 'Finish or leave your current workout first.',
  'nudge_too_soon': '',
  'invite_cap_reached': '',
  'not_buddies': 'You can only invite your buddies.',
  'daily_workout_limit_reached': 'You have reached the workout limit for today.',
};

/// mm:ss, or h:mm:ss from an hour up.
String clockText(Duration d) {
  final s = d.isNegative ? 0 : d.inSeconds;
  final h = s ~/ 3600, m = s % 3600 ~/ 60, sec = s % 60;
  final mm = m.toString().padLeft(2, '0'), ss = sec.toString().padLeft(2, '0');
  return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
}

/// Server time on this phone: offset = server_now - local now, taken when a
/// card arrives. Timers tick locally from [now], never from DateTime.now().
class ServerClock {
  ServerClock([DateTime Function()? local]) : _local = local ?? DateTime.now;
  final DateTime Function() _local;
  Duration offset = Duration.zero;

  void sync(DateTime serverNow) => offset = serverNow.difference(_local());
  DateTime now() => _local().add(offset);
}

/// A running session tied to a workouts row (shared or scheduled) is run and
/// finished from the Workout Schedule card. A session with no workout_id is
/// the dashboard's own solo check-in and keeps using the check-in sheet.
bool runsOnScheduleCard(Map<String, dynamic>? session) => session?['workout_id'] != null;

/// complete_workout worked but finish_checkin_session did not: retry with
/// `finish(..., alreadyCompleted: true)`.
class CreditPending implements Exception {
  final HandshakeError cause;
  const CreditPending(this.cause);
}

class WorkoutCardData {
  final String state;
  final Map<String, dynamic>? workout;
  final List<Map<String, dynamic>> invites;
  final int openInviteCount;
  final DateTime serverNow;
  const WorkoutCardData({
    required this.state,
    this.workout,
    this.invites = const [],
    this.openInviteCount = 0,
    required this.serverNow,
  });

  /// The saved copy's form (SavedCopy): the keys [fromJson] reads.
  Map<String, dynamic> toSaved() => {
        'state': state,
        'workout': workout,
        'invites': invites,
        'open_invite_count': openInviteCount,
        'server_now': serverNow.toUtc().toIso8601String(),
      };

  /// Keys are read by name; jsonb key order is not stable.
  factory WorkoutCardData.fromJson(Map<String, dynamic> j) => WorkoutCardData(
        state: j['state'] as String? ?? 'none',
        workout: j['workout'] == null
            ? null
            : Map<String, dynamic>.from(j['workout'] as Map),
        invites: [
          for (final i in (j['invites'] as List? ?? const []))
            Map<String, dynamic>.from(i as Map)
        ],
        openInviteCount: (j['open_invite_count'] as num?)?.toInt() ?? 0,
        serverNow: DateTime.parse(j['server_now'] as String),
      );
}

/// complete_workout worked but the credit call has not yet: kept on the phone
/// so the next launch or resume can finish the job (credit only, never twice).
class PendingFinish {
  final String id;
  final int minutes;
  const PendingFinish(this.id, this.minutes);
  static const _key = 'pending_finish';

  static Future<void> save(String id, int minutes) async =>
      (await SharedPreferences.getInstance())
          .setString(_key, jsonEncode({'id': id, 'minutes': minutes}));

  static Future<PendingFinish?> load() async {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw == null) return null;
    final m = jsonDecode(raw) as Map;
    return PendingFinish(m['id'] as String, (m['minutes'] as num).toInt());
  }

  static Future<void> clear() async =>
      (await SharedPreferences.getInstance()).remove(_key);
}

/// Re-judges the caller's streaks once their check-in session row is gone
/// (reconcile_my_streaks), so a streak that only the session's grace kept
/// shows its reset now, not at the next hourly run. Best-effort: the hourly run
/// is the fallback, and a server without the RPC yet changes nothing.
Future<void> recheckMyStreaks([Rpc rpc = _supabaseRpc]) async {
  try {
    await rpc('reconcile_my_streaks', const {});
  } catch (_) {}
}

class HandshakeService {
  HandshakeService({Rpc? rpc}) : _rpc = rpc ?? _supabaseRpc;
  final Rpc _rpc;

  Future<Map<String, dynamic>> _call(String fn, Map<String, dynamic> p) async {
    try {
      final r = await _rpc(fn, p);
      final m = r is Map ? Map<String, dynamic>.from(r) : <String, dynamic>{};
      // Every action can change the dashboard's today tray and the Schedule
      // list; the card read and the results the server returns without
      // writing (an overlap to confirm, a finish with nothing to credit)
      // cannot.
      final noop = switch (fn) {
        'get_workout_card' => true,
        'accept_workout_invite' => m['state'] == 'overlap',
        'finish_checkin_session' => m['result'] == 'nothing_to_finish' || m['result'] == 'too_early',
        _ => false,
      };
      if (!noop) markStale({AppTab.dashboard, AppTab.schedule});
      return m;
    } catch (e) {
      throw HandshakeError.from(e);
    }
  }

  Future<WorkoutCardData> card([String? id]) async =>
      WorkoutCardData.fromJson(await _call('get_workout_card', {'p_workout_id': id}));

  Future<Map<String, dynamic>> accept(String id, {bool force = false}) =>
      _call('accept_workout_invite', {'p_workout_id': id, 'p_force': force});
  Future<Map<String, dynamic>> decline(String id) =>
      _call('decline_workout_invite', {'p_workout_id': id});
  Future<Map<String, dynamic>> imHere(String id) => _call('im_here', {'p_workout_id': id});
  Future<Map<String, dynamic>> cantMakeIt(String id) =>
      _call('cant_make_it', {'p_workout_id': id});
  Future<Map<String, dynamic>> goSolo(String id) => _call('go_solo', {'p_workout_id': id});
  Future<Map<String, dynamic>> cancel(String id) =>
      _call('cancel_workout', {'p_workout_id': id});
  Future<Map<String, dynamic>> leave(String id) async {
    final r = await _call('leave_workout', {'p_workout_id': id});
    await recheckMyStreaks(_rpc); // leave_workout deleted my session row
    return r;
  }
  Future<Map<String, dynamic>> nudge(String id) =>
      _call('nudge_workout', {'p_workout_id': id});
  Future<Map<String, dynamic>> changeTime(String id, DateTime date, String time) =>
      _call('change_workout_time', {
        'p_workout_id': id,
        'p_date': date.toIso8601String().split('T')[0],
        'p_time': time,
      });

  /// Finish = complete_workout, THEN finish_checkin_session (the partner is
  /// only credited by the second). A [PendingFinish] is kept between the two.
  /// Pass [alreadyCompleted] to retry just the second, so nothing is
  /// completed or credited twice. The
  /// only place the client calls the credit path.
  Future<Map<String, dynamic>> finish(String id, int minutes,
      {bool alreadyCompleted = false}) async {
    if (!alreadyCompleted) {
      await _call('complete_workout', {'p_workout_id': id, 'p_actual_minutes': minutes});
      await PendingFinish.save(id, minutes);
    }
    try {
      final r = await _call('finish_checkin_session', {'p_workout_id': id});
      await PendingFinish.clear();
      return r;
    } on HandshakeError catch (e) {
      // Nothing left to credit for a workout that is gone or not mine.
      if (e.code == 'not_found' || e.code == 'not_participant') await PendingFinish.clear();
      throw CreditPending(e);
    }
  }
}
