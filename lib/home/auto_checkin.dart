import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/handshake_service.dart' show runsOnScheduleCard;
import '../widgets/workout_checkin_sheet.dart' show checkInGoalMinutes;

/// When a solo session from active_checkin_sessions reaches its goal (the
/// moment Finish unlocks in the sheet), or null: no session, no start time, or
/// a session tied to a workouts row (that one runs on the workout page).
DateTime? checkInGoalAt(Map<String, dynamic>? session) {
  if (session == null || runsOnScheduleCard(session)) return null;
  final started = DateTime.tryParse(session['started_at'] as String? ?? '');
  if (started == null) return null;
  return started.add(
    Duration(minutes: checkInGoalMinutes(session['planned_duration'] as int?)),
  );
}

/// The dashboard may auto-open: a free screen, the first load done, and no
/// check-in starting or being credited. No per-day check: every solo session
/// opens at its goal, also after a check-in earlier the same day.
bool autoCheckInFree({
  required bool screenFree,
  required bool loading,
  required bool checkingIn,
  required bool crediting,
}) => screenFree && !loading && !checkingIn && !crediting;

/// Opens the check-in sheet by itself once a solo session reaches its goal,
/// at most once per session.
///
/// [arm] with the session (on load, on resume, after the sheet closes). A
/// timer fires at the goal; [poke] retries whenever the screen may have freed
/// up (resume, the tab shown again, the minute tick). It opens only when
/// [canOpen] says so (foreground, Home showing, nothing on top, not checked in,
/// nothing in flight). A session counts as seen once it was opened by itself,
/// or once the sheet closed at or after the goal ([sheetClosed]), so a
/// dismissed sheet never comes back by itself. The seen session is kept in
/// [store], so a relaunch does not reopen it either. The key is the
/// session's own row id and start, so a new session is always eligible;
/// [sessionEnded] clears the kept key once the session is finished or
/// cancelled.
class AutoCheckIn {
  AutoCheckIn({
    required this.canOpen,
    required this.open,
    AutoCheckInStore? store,
    DateTime Function()? now,
  }) : store = store ?? AutoCheckInStore.prefs,
       now = now ?? DateTime.now;

  final bool Function() canOpen;

  /// Re-reads the session and shows the sheet; true when it was shown.
  final Future<bool> Function() open;
  final AutoCheckInStore store;
  final DateTime Function() now;

  String? _key;
  DateTime? _goal;
  String? _seen;
  bool _seenLoaded = false;
  bool _opening = false;
  Timer? _timer;

  /// Due: the armed session is past its goal and was not seen.
  @visibleForTesting
  bool get due {
    final goal = _goal;
    return _key != null && goal != null && !now().isBefore(goal) && _key != _seen;
  }

  /// Takes [session] (null: none) for user [uid] and times the goal.
  Future<void> arm(String? uid, Map<String, dynamic>? session) async {
    _timer?.cancel();
    _timer = null;
    final goal = checkInGoalAt(session);
    if (uid == null || goal == null) {
      _key = null;
      _goal = null;
      return;
    }
    if (!_seenLoaded) {
      _seenLoaded = true;
      _seen = await store.read();
    }
    _key = '$uid|${session!['id']}|${session['started_at']}';
    _goal = goal;
    final wait = goal.difference(now());
    _timer = Timer(wait.isNegative ? Duration.zero : wait, poke);
  }

  /// Opens the sheet now if it is due and the screen is free.
  void poke() {
    if (!due || _opening || !canOpen()) return;
    final key = _key!;
    _opening = true;
    _seen = key; // before the await, so a second poke cannot open it again
    open().then((shown) {
      if (shown) {
        unawaited(store.write(key));
      } else if (_seen == key) {
        _seen = null; // the screen changed under the read: try again later
      }
    }, onError: (Object _) {
      if (_seen == key) _seen = null;
    }).whenComplete(() => _opening = false);
  }

  /// The sheet closed (opened by hand or by itself). Open at or after the
  /// goal, the user has seen Finish: never open this session by itself again.
  void sheetClosed() {
    final key = _key;
    if (key == null || !due) return;
    _seen = key;
    unawaited(store.write(key));
  }

  /// The armed session was finished or cancelled. This run never opens it
  /// again (its row can outlive the credit for a moment), and the kept key is
  /// cleared, so nothing stale is left for the next launch.
  void sessionEnded() {
    _seen = _key ?? _seen;
    _key = null;
    _goal = null;
    _timer?.cancel();
    _timer = null;
    unawaited(store.write(''));
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}

/// Where the last seen session key is kept.
class AutoCheckInStore {
  const AutoCheckInStore({required this.read, required this.write});

  final Future<String?> Function() read;
  final Future<void> Function(String key) write;

  static const _prefsKey = 'auto_checkin_seen_session';

  static final prefs = AutoCheckInStore(
    read: () async {
      try {
        return (await SharedPreferences.getInstance()).getString(_prefsKey);
      } catch (_) {
        return null;
      }
    },
    write: (key) async {
      try {
        await (await SharedPreferences.getInstance()).setString(_prefsKey, key);
      } catch (_) {}
    },
  );
}
