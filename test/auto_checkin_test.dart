import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/home/auto_checkin.dart';

/// A clock and timers that move together: testWidgets fakes the timers, the
/// gate reads [now].
class _World {
  _World(this.t);
  final WidgetTester t;
  DateTime now = DateTime.utc(2026, 12, 4, 10);
  bool free = true;
  bool shows = true;
  String? kept;
  int opens = 0;

  late final store = AutoCheckInStore(read: () async => kept, write: (k) async => kept = k);

  AutoCheckIn gate() => AutoCheckIn(
    canOpen: () => free,
    open: () async {
      opens++;
      return shows;
    },
    store: store,
    now: () => now,
  );

  Future<void> wait(Duration d) async {
    now = now.add(d);
    await t.pump(d);
  }

  /// A solo session started [ago] with a [goal]-minute plan.
  Map<String, dynamic> session(Duration ago, {int goal = 30, String? workoutId}) => {
    'started_at': now.subtract(ago).toIso8601String(),
    'planned_duration': goal,
    if (workoutId != null) 'workout_id': workoutId,
  };
}

void main() {
  test('the goal is start plus the plan, at least 15 minutes; none for a workout-page session', () {
    final start = DateTime.utc(2026, 12, 4, 10);
    Map<String, dynamic> s(int? plan, {String? w}) =>
        {'started_at': start.toIso8601String(), 'planned_duration': plan, 'workout_id': w};
    expect(checkInGoalAt(s(45)), start.add(const Duration(minutes: 45)));
    expect(checkInGoalAt(s(5)), start.add(const Duration(minutes: 15)));
    expect(checkInGoalAt(s(null)), start.add(const Duration(minutes: 30)));
    expect(checkInGoalAt(s(45, w: 'w1')), isNull);
    expect(checkInGoalAt(null), isNull);
    expect(checkInGoalAt({'planned_duration': 30}), isNull);
  });

  testWidgets('foreground: opens by itself at the goal, once', (t) async {
    final w = _World(t);
    final g = w.gate();
    await g.arm('u', w.session(const Duration(minutes: 20)));
    await w.wait(const Duration(minutes: 9));
    expect(w.opens, 0, reason: 'a minute before the goal');
    await w.wait(const Duration(minutes: 1));
    expect(w.opens, 1);
    g.poke();
    await w.wait(const Duration(minutes: 5));
    g.poke();
    expect(w.opens, 1, reason: 'never twice');
    g.dispose();
  });

  testWidgets('cold start at the goal: opens, also when an earlier run showed it', (t) async {
    final w = _World(t);
    final s = w.session(const Duration(minutes: 40));
    for (var launch = 1; launch <= 2; launch++) {
      final g = w.gate();
      await g.arm('u', s);
      await t.pump(Duration.zero);
      expect(w.opens, launch);
      g.sheetClosed();
      g.dispose();
    }
    expect(w.kept, isNull, reason: 'seen is not persisted');
  });

  testWidgets('goal passed in the background: opens on return, and again on the next', (t) async {
    final w = _World(t);
    final g = w.gate();
    final s = w.session(const Duration(minutes: 20));
    await g.arm('u', s);
    w.free = false; // backgrounded at the goal
    await w.wait(const Duration(minutes: 30));
    expect(w.opens, 0);
    for (var back = 1; back <= 2; back++) {
      w.free = true;
      g.returned();
      await g.arm('u', s); // Home re-reads the session and re-arms
      await t.pump(Duration.zero);
      expect(w.opens, back);
      g.sheetClosed();
    }
    g.dispose();
  });

  testWidgets('dismissed: stays away while the app stays in the foreground', (t) async {
    final w = _World(t);
    final s = w.session(const Duration(minutes: 29));
    final g = w.gate();
    await g.arm('u', s);
    await w.wait(const Duration(minutes: 1));
    expect(w.opens, 1);
    g.sheetClosed(); // the user closed it
    await g.arm('u', s);
    await w.wait(const Duration(minutes: 2));
    g.poke();
    expect(w.opens, 1);
    g.dispose();
  });

  testWidgets('started from the picker and closed past the goal: no reopen', (t) async {
    final w = _World(t);
    final g = w.gate();
    final s = w.session(const Duration(minutes: 40));
    g.sheetClosed(); // not armed yet
    await g.arm('u', s); // what _afterSheet does next
    g.sheetClosed();
    await w.wait(const Duration(minutes: 1));
    g.poke();
    expect(w.opens, 0);
    g.dispose();
  });

  testWidgets('finished: no open on return or relaunch, even with its row left', (t) async {
    final w = _World(t);
    final s = w.session(const Duration(minutes: 40));
    final g = w.gate();
    await g.arm('u', s);
    await t.pump(Duration.zero);
    expect(w.opens, 1);
    final finished = g.finishedLocally('u', s, () async => throw Exception('offline'));
    await finished;
    g.returned();
    g.poke(); // before the re-read lands
    await g.arm('u', s);
    await t.pump(Duration.zero);
    expect(w.opens, 1);
    await w.wait(const Duration(seconds: 2)); // the one delete retry
    g.dispose();

    final relaunched = w.gate();
    await relaunched.arm('u', s);
    await t.pump(Duration.zero);
    expect(w.opens, 1);
    relaunched.dispose();
  });

  testWidgets('before the goal: a start or a return opens nothing', (t) async {
    final w = _World(t);
    final g = w.gate();
    final s = w.session(const Duration(minutes: 5));
    await g.arm('u', s);
    g.returned();
    await g.arm('u', s);
    await w.wait(const Duration(minutes: 1));
    g.poke();
    expect(w.opens, 0);
    g.dispose();
  });

  testWidgets('opened by hand past the goal and closed: never opens by itself', (t) async {
    final w = _World(t);
    final s = w.session(const Duration(minutes: 20));
    final g = w.gate();
    w.free = false; // the user has the sheet open
    await g.arm('u', s);
    await w.wait(const Duration(minutes: 12));
    g.sheetClosed();
    w.free = true;
    g.poke();
    await w.wait(const Duration(minutes: 1));
    expect(w.opens, 0);
    g.dispose();
  });

  testWidgets('closed before the goal: still opens at the goal', (t) async {
    final w = _World(t);
    final g = w.gate();
    await g.arm('u', w.session(const Duration(minutes: 5)));
    g.sheetClosed();
    await w.wait(const Duration(minutes: 25));
    expect(w.opens, 1);
    g.dispose();
  });

  testWidgets('covered at the goal (sheet, dialog, other tab): opens when a poke finds it free', (t) async {
    final w = _World(t);
    final g = w.gate();
    await g.arm('u', w.session(const Duration(minutes: 29)));
    w.free = false;
    await w.wait(const Duration(minutes: 3));
    g.poke();
    expect(w.opens, 0);
    w.free = true;
    g.poke(); // back on Home, or the minute tick
    await t.pump(Duration.zero);
    expect(w.opens, 1);
    g.dispose();
  });

  testWidgets('the screen changed during the read: not seen, opens on a later poke', (t) async {
    final w = _World(t);
    final g = w.gate();
    w.shows = false;
    await g.arm('u', w.session(const Duration(minutes: 29)));
    await w.wait(const Duration(minutes: 1));
    expect(w.opens, 1);
    w.shows = true;
    g.poke();
    await t.pump(Duration.zero);
    expect(w.opens, 2);
    g.dispose();
  });

  testWidgets('a session gone at the re-read is dropped, not retried every minute', (t) async {
    final w = _World(t);
    late AutoCheckIn g;
    g = AutoCheckIn(
      canOpen: () => true,
      open: () async {
        w.opens++;
        await g.arm('u', null); // what the dashboard does when the read finds none
        return false;
      },
      store: w.store,
      now: () => w.now,
    );
    await g.arm('u', w.session(const Duration(minutes: 40)));
    await t.pump(Duration.zero);
    expect(w.opens, 1);
    for (var i = 0; i < 3; i++) {
      await w.wait(const Duration(minutes: 1));
      g.poke();
    }
    expect(w.opens, 1);
    g.dispose();
  });

  testWidgets('a workout-page session, no session or no user never opens', (t) async {
    final w = _World(t);
    final g = w.gate();
    for (final (uid, s) in [
      ('u', w.session(const Duration(minutes: 40), workoutId: 'w1')),
      ('u', null),
      (null, w.session(const Duration(minutes: 40))),
    ]) {
      await g.arm(uid, s);
      await w.wait(const Duration(minutes: 1));
      g.poke();
    }
    expect(w.opens, 0);
    g.dispose();
  });

  testWidgets('the next session opens at its own goal', (t) async {
    final w = _World(t);
    final g = w.gate();
    await g.arm('u', w.session(const Duration(minutes: 30)));
    await t.pump(Duration.zero);
    g.sheetClosed();
    expect(w.opens, 1);
    await g.arm('u', w.session(Duration.zero, goal: 15));
    await w.wait(const Duration(minutes: 15));
    expect(w.opens, 2);
    g.dispose();
  });

  // A tripwire on the dashboard side: the auto path opens only the resume
  // sheet, and only when nothing is in the way.
  test('the dashboard opens only the resume sheet by itself, behind every guard', () {
    final src = File('lib/home/dashboard_page.dart').readAsStringSync();
    String body(String head) {
      final i = src.indexOf(head);
      expect(i, isNonNegative, reason: head);
      return src.substring(i, src.indexOf('\n  }\n', i));
    }

    final open = body('Future<bool> _autoOpenSheet() async {');
    expect(open, isNot(contains('_handleCheckIn')), reason: 'never the workout picker');
    expect(open, isNot(contains('WorkoutPage')), reason: 'never the workout page');
    expect(open, contains('checkInGoalAt(session) == null'));
    expect(open, contains('_screenFreeForSheet()'), reason: 're-checked after the read');
    expect(open, contains('_autoCheckIn.arm('), reason: 'a vanished session is dropped');
    expect(src, contains('if (hiddenAt != null) _autoCheckIn.returned();'),
        reason: 'only a real return from the background re-opens');

    final free = src.substring(src.indexOf('bool _autoCheckInFree() =>'));
    for (final g in ['_screenFreeForSheet()', 'loading: _isLoading', 'checkingIn: _isCheckingIn', 'crediting: _crediting']) {
      expect(free.substring(0, free.indexOf(';')), contains(g));
    }
    expect(free.substring(0, free.indexOf(';')), isNot(contains('_hasCheckedInToday')),
        reason: 'no per-day gate: every solo session opens');
    final screen = src.substring(src.indexOf('bool _screenFreeForSheet() =>'));
    for (final g in [
      '?? AppLifecycleState.resumed',
      'weeklyPlanScreenIsFree(context)',
      '!WorkoutCelebration.isShowing',
      '!_planWaiter.waiting',
      '!_isBreakDialogOpen',
    ]) {
      expect(screen.substring(0, screen.indexOf(';')), contains(g));
    }
  });
}
