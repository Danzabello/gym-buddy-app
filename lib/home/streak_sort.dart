part of '../home_screen.dart';

// ═══════════════════════════════════════════════════════════════
// STREAK SORT: who climbs with me, and what is saved of it
// ═══════════════════════════════════════════════════════════════

/// The one failure colour: a muted coral (owner spec, 2026-11-21), for the
/// "Couldn't save" line on the climb. Raw hex on purpose.
const Color kStreakSortFailColor = Color(0xFFE5837A);

/// How many friends the dashboard's wheel draws (Coach Max has his own slot
/// besides).
const int kWheelFriendSlots = 4;

/// A saved value read back: one of the four, else Highest Streak (null, an old
/// "bestAllTime" or "mostRecent", anything unknown).
@visibleForTesting
StreakSortMode parseStreakSort(Object? raw) => StreakSortMode.values.firstWhere(
      (m) => m.name == raw,
      orElse: () => StreakSortMode.highestCurrent,
    );

/// The buddies [mode] puts on the wheel and on the climb, in its order: the
/// first [kWheelFriendSlots]. Favorites: only the starred ones.
@visibleForTesting
List<TeamStreak> wheelBuddies(List<TeamStreak> streaks, StreakSortMode mode) =>
    sortStreaks(streaks, mode)
        .where((s) => mode != StreakSortMode.favorites || s.isFavorite)
        .take(kWheelFriendSlots)
        .toList();

/// [streaks] with the teams in [order] first, in that order.
@visibleForTesting
List<TeamStreak> inCustomOrder(List<TeamStreak> streaks, List<String> order) {
  int place(TeamStreak s) {
    final i = order.indexOf(s.teamId);
    return i < 0 ? order.length : i;
  }

  final sorted = [...streaks];
  mergeSort(sorted, compare: (a, b) => place(a).compareTo(place(b)));
  return sorted;
}

/// The places on the mountain, from the top: the longest current streak first,
/// equal ones as the filter has them.
@visibleForTesting
List<TeamStreak> climbOrder(List<TeamStreak> buddies) =>
    sortStreaks(buddies, StreakSortMode.highestCurrent);

/// Whether switching the sort from [from] to [to] changes what the wheel
/// draws. When it does not there is nothing on the dashboard to redraw.
@visibleForTesting
bool streakSortChangesOrder(List<TeamStreak> streaks, StreakSortMode from, StreakSortMode to) {
  List<String> order(StreakSortMode mode) =>
      [for (final s in wheelBuddies(streaks, mode)) s.teamId];
  return from != to && !listEquals(order(from), order(to));
}

const kStreakSortSaving = 'Saving...';

/// What there is to say about the save, from state alone: [shown] against [saved]. While
/// the saved value is not known (the read has not answered) there is nothing
/// to say until a save has failed: then only that, with no "will open on" part.
@visibleForTesting
String? streakSortStatus({
  required StreakSortMode shown,
  required StreakSortMode? saved,
  bool failed = false,
}) {
  if (saved == null) {
    return failed ? "Couldn't save. Showing ${shown.displayName} for now." : null;
  }
  if (shown == saved) {
    return 'Remembered. The app will open on ${shown.displayName} next time.';
  }
  return "Couldn't save. Showing ${shown.displayName} for now. "
      'The app will open on ${saved.displayName} next time.';
}

/// The sort on screen and the sort saved, and the saving between them.
/// Tapping applies at once; the write comes after and never holds the screen.
@visibleForTesting
class StreakSortController extends ChangeNotifier {
  StreakSortController({
    required this.write,
    void Function(Object, StackTrace?, String)? report,
    this.slowAfter = const Duration(milliseconds: 600),
  }) : _report = report ?? reportNonFatal;

  /// How long the newest save may be out before the line says "Saving...".
  final Duration slowAfter;

  /// Saves the sort (and, for Custom, its order). Throws when it fails.
  final Future<void> Function(StreakSortMode mode, List<String>? customOrder) write;
  final void Function(Object, StackTrace?, String) _report;

  StreakSortMode _shown = StreakSortMode.highestCurrent;
  StreakSortMode? _saved; // null until the server has answered
  bool _touched = false; // the user chose a sort this session
  int _seq = 0; // the newest save; an older one's result is ignored
  int _pending = 0;
  bool _failed = false; // the newest save failed; a later success clears it
  bool _saving = false; // the newest save is out
  bool _slow = false; // ... and has been out longer than [slowAfter]
  Timer? _slowTimer;
  // What the line said when the first save of a run started: it keeps saying
  // that while saves are out, so a save in flight never reads as a failure.
  ({StreakSortMode shown, StreakSortMode? saved, bool failed})? _before;

  StreakSortMode get shown => _shown;

  /// What the app opens on next time, as far as it is known.
  StreakSortMode? get saved => _saved;

  /// The newest save failed. Matters when [saved] is unknown: then there is no
  /// saved sort to compare the shown one with.
  bool get failed => _failed;

  /// The newest save is out.
  bool get saving => _saving;

  /// What there is to say about the save. While a save is out it keeps the text it had
  /// before (never "Couldn't save" or the new "Remembered" yet); after
  /// [slowAfter] it says "Saving..."; then the result. Null when there is
  /// nothing to say.
  String? get statusLine {
    if (_saving) {
      if (_slow) return kStreakSortSaving;
      final b = _before!;
      return streakSortStatus(shown: b.shown, saved: b.saved, failed: b.failed);
    }
    return streakSortStatus(shown: _shown, saved: _saved, failed: _failed);
  }

  /// Whether [statusLine] is a failure (coral). "Saving..." never is.
  bool get statusIsFailure {
    if (_saving) {
      if (_slow) return false;
      final b = _before!;
      return b.saved == null ? b.failed : b.saved != b.shown;
    }
    return _saved == null ? _failed : _saved != _shown;
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    super.dispose();
  }

  /// The first paint from the saved copy: what is shown, not what is saved.
  void paint(Object? raw) {
    if (_touched) return;
    _shown = parseStreakSort(raw);
    notifyListeners();
  }

  /// The server answered with [raw]. Nothing is written back, whatever it is:
  /// an unknown value shows Highest Streak and stays as it is on the server.
  /// After a tap this session the user's pick stays and this is ignored.
  void loaded(Object? raw) {
    if (_touched) return;
    _shown = _saved = parseStreakSort(raw);
    notifyListeners();
  }

  /// A tap (or, for Custom, the picker's Save with [customOrder]). Returns
  /// whether it was saved. The sort shows at once and stays on screen if the
  /// save fails; the saved value then stays as it was.
  Future<bool> choose(StreakSortMode mode, {List<String>? customOrder}) async {
    final before = (shown: _shown, saved: _saved, failed: _failed);
    _touched = true;
    if (_shown != mode) {
      _shown = mode;
      notifyListeners(); // on screen before anything is written
    }
    // The same as saved needs no write, unless a save of another sort is still
    // out: then this tap has to win over it.
    if (mode == _saved && customOrder == null && _pending == 0) {
      if (_failed) {
        _failed = false;
        notifyListeners();
      }
      return true;
    }

    final seq = ++_seq;
    _pending++;
    // This save is now the newest: it replaces the pending state, and "Saving..."
    // waits [slowAfter] from here.
    if (!_saving) _before = before;
    _saving = true;
    _slow = false;
    _slowTimer?.cancel();
    _slowTimer = Timer(slowAfter, () {
      if (_saving && seq == _seq) {
        _slow = true;
        notifyListeners();
      }
    });
    notifyListeners();
    try {
      await write(mode, customOrder);
    } catch (e, st) {
      _pending--;
      if (isReportableError(e)) _report(e, st, 'streak_sort_save');
      if (seq == _seq) {
        // The newest save failed; an older one failing changes nothing.
        _saving = false;
        _slowTimer?.cancel();
        _failed = true;
        notifyListeners();
      }
      return false;
    }
    _pending--;
    if (seq != _seq) return true; // a newer tap came after this one: its result decides
    _saving = false;
    _slowTimer?.cancel();
    _saved = mode;
    _failed = false;
    notifyListeners();
    return true;
  }
}
