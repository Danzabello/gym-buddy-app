import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/debug_logger.dart';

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
/// and again on every app start or return from the background until the
/// session is finished: at most once per foreground.
///
/// [arm] with the session (on load, on resume, after the sheet closes). A
/// timer fires at the goal; [poke] retries whenever the screen may have freed
/// up (resume, the tab shown again, the minute tick). It opens only when
/// [canOpen] says so (foreground, Home showing, nothing on top, not checked in,
/// nothing in flight). A session counts as seen once it was opened by itself,
/// or once the sheet closed at or after the goal ([sheetClosed]), so a
/// dismissed sheet stays away while the app stays in the foreground. Seen is
/// memory only and [returned] forgets it. The key is the session's own row id
/// and start, so a new session is always eligible. [sessionEnded] drops the
/// session once its row is gone (a cancel, or a credit the server finished).
/// A session finished on the client only goes through [finishedLocally]: it
/// is marked done in [store] before its row is
/// deleted, and a done session found again at [arm] (the app was killed
/// before the delete) never opens; its orphan row is deleted instead.
class AutoCheckIn {
  AutoCheckIn({
    required this.canOpen,
    required this.open,
    AutoCheckInStore? store,
    DateTime Function()? now,
    this.dropOrphan,
    this.retryAfter = const Duration(seconds: 2),
  }) : store = store ?? AutoCheckInStore.prefs,
       now = now ?? DateTime.now;

  final bool Function() canOpen;

  /// Re-reads the session and shows the sheet; true when it was shown.
  final Future<bool> Function() open;
  final AutoCheckInStore store;
  final DateTime Function() now;

  /// Deletes user [uid]'s orphan row [session] (a done session that
  /// survived a kill). Null: left alone.
  final Future<void> Function(String uid, Map<String, dynamic> session)? dropOrphan;

  /// The wait before the one retry of a failed row delete.
  final Duration retryAfter;

  static const _donePrefix = 'done:';

  static String _keyOf(String uid, Map<String, dynamic> session) =>
      '$uid|${session['id']}|${session['started_at']}';

  String? _key;
  DateTime? _goal;
  String? _seen;
  String? _done; // finished on the client, row delete not yet confirmed
  bool _doneLoaded = false;
  bool _opening = false;
  Timer? _timer;

  /// Due: the armed session is past its goal, not seen and not finished.
  @visibleForTesting
  bool get due {
    final goal = _goal;
    return _key != null &&
        goal != null &&
        !now().isBefore(goal) &&
        _key != _seen &&
        _key != _done;
  }

  /// The app came back from the background: a dismissed sheet may open again.
  void returned() => _seen = null;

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
    if (!_doneLoaded) {
      _doneLoaded = true;
      final kept = await store.read();
      if (kept != null && kept.startsWith(_donePrefix)) {
        _done = kept.substring(_donePrefix.length);
      }
    }
    final key = _keyOf(uid, session!);
    if (key == _done) {
      // Finished and credited here, but the app died before its row went.
      _key = null;
      _goal = null;
      final drop = dropOrphan;
      if (drop != null) unawaited(_deleteThenForget(key, () => drop(uid, session)));
      return;
    }
    _key = key;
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
      if (!shown && _seen == key) {
        _seen = null; // the screen changed under the read: try again later
      }
    }, onError: (Object _) {
      if (_seen == key) _seen = null;
    }).whenComplete(() => _opening = false);
  }

  /// The sheet closed (opened by hand or by itself). Open at or after the
  /// goal, the user has seen Finish: not again in this foreground.
  void sheetClosed() {
    if (due) _seen = _key;
  }

  /// The armed session's row is gone (cancelled, or credited by the server,
  /// which deletes it). It is disarmed, and any done mark is cleared, so
  /// nothing stale is left for the next launch.
  void sessionEnded() {
    _seen = _key ?? _seen;
    _done = null;
    _key = null;
    _goal = null;
    _timer?.cancel();
    _timer = null;
    unawaited(store.write(''));
  }

  /// User [uid]'s [session] was finished on the client only (no server call,
  /// so its row is still there). Marks it done first, then runs [delete]; the
  /// mark is cleared only once a delete succeeded. A failed delete keeps the
  /// mark and is retried once after [retryAfter], in the background. Completes
  /// after the mark is kept and the first delete attempt.
  Future<void> finishedLocally(
      String uid, Map<String, dynamic> session, Future<void> Function() delete) async {
    final key = _keyOf(uid, session);
    _seen = _done = key;
    await store.write('$_donePrefix$key');
    if (await _tryDelete(key, delete)) return;
    unawaited(Future<void>.delayed(retryAfter, () => _retryDelete(key, delete)));
  }

  Future<void> _deleteThenForget(String key, Future<void> Function() delete) async {
    if (await _tryDelete(key, delete)) return;
    await Future<void>.delayed(retryAfter);
    await _retryDelete(key, delete);
  }

  Future<void> _retryDelete(String key, Future<void> Function() delete) async {
    if (!await _tryDelete(key, delete)) {
      debugLog('Auto check-in: could not delete finished session row $key, kept its mark');
    }
  }

  /// One delete attempt; on success the done mark for [key] is cleared
  /// (unless another session's key replaced it meanwhile).
  Future<bool> _tryDelete(String key, Future<void> Function() delete) async {
    try {
      await delete();
    } catch (_) {
      return false;
    }
    if (_done == key) {
      _done = null;
      await store.write('');
    }
    return true;
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
  }
}

/// Where the done mark of a session finished on the client is kept.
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
