import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/home_screen.dart';
import 'package:gym_buddy_app/services/team_streak_service.dart';
import 'package:gym_buddy_app/utils/crash_report.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

typedef _Write = (StreakSortMode, List<String>?);

/// A button per sort, and what the controller has to say.
Widget _line(StreakSortController ctl) => MaterialApp(
      home: ListenableBuilder(
        listenable: ctl,
        builder: (_, _) => Column(children: [
          for (final mode in StreakSortMode.values)
            TextButton(
              key: ValueKey('streak_sort_card_${mode.name}'),
              onPressed: () => unawaited(ctl.choose(mode)),
              child: const SizedBox(height: 20),
            ),
          if (ctl.statusLine case final text?)
            Text(text, key: const ValueKey('streak_sort_status')),
        ]),
      ),
    );

void main() {
  /// A controller whose writes are recorded; [onWrite] decides what a write does.
  ({StreakSortController ctl, List<_Write> writes, List<String> reports}) make({
    Future<void> Function(StreakSortMode, List<String>?)? onWrite,
  }) {
    final writes = <_Write>[];
    final reports = <String>[];
    final ctl = StreakSortController(
      write: (mode, order) {
        writes.add((mode, order));
        return onWrite == null ? Future.value() : onWrite(mode, order);
      },
      report: (e, st, label) => reports.add(label),
    );
    return (ctl: ctl, writes: writes, reports: reports);
  }

  group('the enum', () {
    test('has exactly the four sorts, in the order the sheet shows them', () {
      expect(StreakSortMode.values.map((m) => m.displayName),
          ['Highest Streak', 'Most Workouts', 'Favorites', 'Custom']);
    });
  });

  group('loading', () {
    test('each of the four saved values restores', () {
      for (final mode in StreakSortMode.values) {
        final t = make();
        t.ctl.loaded(mode.name);
        expect(t.ctl.shown, mode);
        expect(t.ctl.saved, mode);
      }
    });

    test('null and unknown values, old ones included, read as Highest Streak', () {
      for (final raw in [null, '', 'mostRecent', 'bestAllTime', 'mostUrgent', 'alphabetical',
          'recent', 'risk', 'az', 'garbage', 7]) {
        final t = make();
        t.ctl.loaded(raw);
        expect(t.ctl.shown, StreakSortMode.highestCurrent, reason: '$raw');
        expect(t.ctl.saved, StreakSortMode.highestCurrent, reason: '$raw');
      }
    });

    test('a failed read keeps the default, shows no status line and writes nothing', () {
      final t = make();
      // The read failed or was offline: loaded() is never called.
      expect(t.ctl.shown, StreakSortMode.highestCurrent);
      expect(t.ctl.saved, isNull);
      expect(streakSortStatus(shown: t.ctl.shown, saved: t.ctl.saved), isNull);
      expect(t.writes, isEmpty);
    });

    test('nothing is written on load, whatever the saved value is', () {
      final t = make();
      t.ctl.loaded('favorites');
      t.ctl.paint('mostRecent');
      t.ctl.loaded(null);
      t.ctl.loaded('custom');
      expect(t.writes, isEmpty);
    });

    test('the first paint from the saved copy shows a sort without claiming it is saved', () {
      final t = make();
      t.ctl.paint('favorites');
      expect(t.ctl.shown, StreakSortMode.favorites);
      expect(t.ctl.saved, isNull);
    });

    test('a later load does not undo a pick made this session', () async {
      final t = make();
      t.ctl.loaded('highestCurrent');
      await t.ctl.choose(StreakSortMode.mostWorkouts);
      t.ctl.loaded('highestCurrent'); // a refresh read the older server value
      expect(t.ctl.shown, StreakSortMode.mostWorkouts);
    });
  });

  group('saving', () {
    test('a tap on a different sort writes once, and shows before the write finishes', () async {
      final pending = Completer<void>();
      final t = make(onWrite: (_, __) => pending.future);
      t.ctl.loaded('highestCurrent');

      final done = t.ctl.choose(StreakSortMode.favorites);
      expect(t.ctl.shown, StreakSortMode.favorites); // on screen at once
      expect(t.ctl.saved, StreakSortMode.highestCurrent); // not saved yet
      expect(t.writes, [(StreakSortMode.favorites, null)]);

      pending.complete();
      expect(await done, isTrue);
      expect(t.ctl.saved, StreakSortMode.favorites);
      expect(t.writes, hasLength(1));
    });

    test('a tap on the sort already saved writes nothing', () async {
      final t = make();
      t.ctl.loaded('mostWorkouts');
      expect(await t.ctl.choose(StreakSortMode.mostWorkouts), isTrue);
      expect(t.writes, isEmpty);
    });

    test('Custom with its order is always written, with the order', () async {
      final t = make();
      t.ctl.loaded('custom');
      await t.ctl.choose(StreakSortMode.custom, customOrder: ['t1', 't2']);
      expect(t.writes, hasLength(1));
      expect(t.writes.single.$1, StreakSortMode.custom);
      expect(t.writes.single.$2, ['t1', 't2']);
    });

    test('a failed save keeps the tapped sort on screen and leaves the saved value as it was', () async {
      final t = make(onWrite: (_, __) async => throw StateError('server error'));
      t.ctl.loaded('highestCurrent');
      expect(await t.ctl.choose(StreakSortMode.favorites), isFalse);
      expect(t.ctl.shown, StreakSortMode.favorites);
      expect(t.ctl.saved, StreakSortMode.highestCurrent);
    });

    test('rapid taps: the last tap wins and an older save finishing later is ignored', () async {
      final first = Completer<void>();
      final second = Completer<void>();
      final t = make(onWrite: (mode, _) =>
          mode == StreakSortMode.mostWorkouts ? first.future : second.future);
      t.ctl.loaded('highestCurrent');

      final a = t.ctl.choose(StreakSortMode.mostWorkouts);
      final b = t.ctl.choose(StreakSortMode.favorites);
      expect(t.ctl.shown, StreakSortMode.favorites);

      second.complete(); // the newer save finishes first
      await b;
      expect(t.ctl.saved, StreakSortMode.favorites);

      first.complete(); // the older one finishes after it
      await a;
      expect(t.ctl.saved, StreakSortMode.favorites); // not overwritten
      expect(t.ctl.shown, StreakSortMode.favorites);
    });

    test('tapping back to the saved sort while another save is out still writes, so the last tap wins', () async {
      final slow = Completer<void>();
      final t = make(onWrite: (mode, _) =>
          mode == StreakSortMode.mostWorkouts ? slow.future : Future.value());
      t.ctl.loaded('highestCurrent');

      final a = t.ctl.choose(StreakSortMode.mostWorkouts); // out, slow
      await t.ctl.choose(StreakSortMode.highestCurrent); // back to the saved one
      expect(t.writes.map((w) => w.$1),
          [StreakSortMode.mostWorkouts, StreakSortMode.highestCurrent]);
      expect(t.ctl.saved, StreakSortMode.highestCurrent);

      slow.complete();
      await a;
      expect(t.ctl.saved, StreakSortMode.highestCurrent); // the older result is ignored
    });

    test('a real error is reported with a clear label; the network being down is not', () async {
      var t = make(onWrite: (_, __) async => throw StateError('bug'));
      t.ctl.loaded('highestCurrent');
      await t.ctl.choose(StreakSortMode.favorites);
      expect(t.reports, ['streak_sort_save']);

      for (final skipped in <Object>[
        const SocketException('down'),
        TimeoutException('slow'),
        AuthException('expired'),
        const PostgrestException(message: 'jwt expired', code: 'PGRST301'),
      ]) {
        t = make(onWrite: (_, __) async => throw skipped);
        t.ctl.loaded('highestCurrent');
        await t.ctl.choose(StreakSortMode.favorites);
        expect(t.reports, isEmpty, reason: '$skipped');
      }
    });

    test('isReportableError says the same thing the helper acts on', () {
      expect(isReportableError(StateError('bug')), isTrue);
      expect(isReportableError(const PostgrestException(message: 'denied', code: '42501')), isTrue);
      expect(isReportableError(const SocketException('down')), isFalse);
      expect(isReportableError(AuthException('expired')), isFalse);
    });
  });

  group('the status line', () {
    test('saved: Remembered, with the sort name', () {
      expect(streakSortStatus(shown: StreakSortMode.favorites, saved: StreakSortMode.favorites),
          'Remembered. The app will open on Favorites next time.');
    });

    test('not saved: says what shows now and what the app opens on', () {
      expect(streakSortStatus(shown: StreakSortMode.custom, saved: StreakSortMode.highestCurrent),
          "Couldn't save. Showing Custom for now. The app will open on Highest Streak next time.");
    });

    test('a later successful save clears the failure line by itself', () async {
      var fail = true;
      final t = make(onWrite: (_, __) async {
        if (fail) throw StateError('server error');
      });
      t.ctl.loaded('highestCurrent');

      await t.ctl.choose(StreakSortMode.mostWorkouts);
      expect(streakSortStatus(shown: t.ctl.shown, saved: t.ctl.saved)!, startsWith("Couldn't save."));

      fail = false;
      await t.ctl.choose(StreakSortMode.mostWorkouts); // tapped again, saved this time
      expect(streakSortStatus(shown: t.ctl.shown, saved: t.ctl.saved),
          'Remembered. The app will open on Most Workouts next time.');
    });
  });

  group('a tap', () {
    Widget app(StreakSortController ctl) => _line(ctl);
    Finder card(StreakSortMode m) => find.byKey(ValueKey('streak_sort_card_${m.name}'));

    testWidgets('a tap applies at once and writes once; the line says Remembered', (t) async {
      final k = make();
      k.ctl.loaded('highestCurrent');
      await t.pumpWidget(app(k.ctl));

      await t.tap(card(StreakSortMode.mostWorkouts));
      await t.pump();
      expect(k.ctl.shown, StreakSortMode.mostWorkouts);
      expect(k.writes, [(StreakSortMode.mostWorkouts, null)]);
      expect(find.text('Remembered. The app will open on Most Workouts next time.'), findsOneWidget);
    });

    testWidgets('a failed save keeps the tap on screen and shows the failure line, then a success clears it', (t) async {
      var fail = true;
      final k = make(onWrite: (_, __) async {
        if (fail) throw StateError('server error');
      });
      k.ctl.loaded('highestCurrent');
      await t.pumpWidget(app(k.ctl));

      await t.tap(card(StreakSortMode.favorites));
      await t.pump();
      await t.pump();
      expect(find.text("Couldn't save. Showing Favorites for now. The app will open on Highest Streak next time."),
          findsOneWidget);

      fail = false;
      await t.tap(card(StreakSortMode.favorites));
      await t.pump();
      await t.pump();
      expect(find.text('Remembered. The app will open on Favorites next time.'), findsOneWidget);
      expect(find.textContaining("Couldn't save"), findsNothing);
    });

    testWidgets('with the saved value unknown there is no status line', (t) async {
      final k = make();
      await t.pumpWidget(app(k.ctl));
      expect(find.byKey(const ValueKey('streak_sort_status')), findsNothing);
    });
  });

  group('a save that fails while the saved value is unknown', () {
    test('the line says only what shows now; nothing tapped says nothing', () {
      expect(streakSortStatus(shown: StreakSortMode.custom, saved: null, failed: true),
          "Couldn't save. Showing Custom for now.");
      expect(streakSortStatus(shown: StreakSortMode.custom, saved: null, failed: true),
          isNot(contains('will open on')));
      expect(streakSortStatus(shown: StreakSortMode.highestCurrent, saved: null), isNull);
      expect(streakSortStatus(shown: StreakSortMode.highestCurrent, saved: null, failed: false), isNull);
    });

    test('the controller tracks it: set by a failure, cleared by a later success', () async {
      var fail = true;
      final t = make(onWrite: (_, __) async {
        if (fail) throw StateError('server error');
      });
      // The first read never answered: saved is unknown.
      expect(t.ctl.saved, isNull);
      expect(t.ctl.failed, isFalse);
      expect(streakSortStatus(shown: t.ctl.shown, saved: t.ctl.saved, failed: t.ctl.failed), isNull);

      await t.ctl.choose(StreakSortMode.favorites);
      expect(t.ctl.failed, isTrue);
      expect(t.ctl.saved, isNull);
      expect(streakSortStatus(shown: t.ctl.shown, saved: t.ctl.saved, failed: t.ctl.failed),
          "Couldn't save. Showing Favorites for now.");

      fail = false;
      await t.ctl.choose(StreakSortMode.favorites); // tapped again: retried, and saved
      expect(t.ctl.failed, isFalse);
      expect(t.ctl.saved, StreakSortMode.favorites);
      expect(streakSortStatus(shown: t.ctl.shown, saved: t.ctl.saved, failed: t.ctl.failed),
          'Remembered. The app will open on Favorites next time.');
    });

    test('an older save failing after a newer one does not raise the flag', () async {
      final older = Completer<void>();
      final t = make(onWrite: (mode, _) =>
          mode == StreakSortMode.mostWorkouts ? older.future : Future.value());
      final a = t.ctl.choose(StreakSortMode.mostWorkouts);
      await t.ctl.choose(StreakSortMode.favorites); // newer, saved
      older.completeError(StateError('late failure'));
      await a;
      expect(t.ctl.failed, isFalse);
      expect(t.ctl.saved, StreakSortMode.favorites);
    });

    test('with the saved value known, tapping it again after a failure clears the flag', () async {
      var fail = true;
      final t = make(onWrite: (_, __) async {
        if (fail) throw StateError('server error');
      });
      t.ctl.loaded('highestCurrent');
      await t.ctl.choose(StreakSortMode.mostWorkouts);
      expect(t.ctl.failed, isTrue);
      await t.ctl.choose(StreakSortMode.highestCurrent); // back to what is saved
      expect(t.ctl.failed, isFalse);
      expect(streakSortStatus(shown: t.ctl.shown, saved: t.ctl.saved, failed: t.ctl.failed),
          'Remembered. The app will open on Highest Streak next time.');
    });

    Widget sheetApp(StreakSortController ctl) => _line(ctl);

    testWidgets('the line is the short failure line, then Remembered after a success', (t) async {
      var fail = true;
      final k = make(onWrite: (_, __) async {
        if (fail) throw StateError('server error');
      });
      await t.pumpWidget(sheetApp(k.ctl));
      expect(find.byKey(const ValueKey('streak_sort_status')), findsNothing); // nothing tapped

      await t.tap(find.byKey(const ValueKey('streak_sort_card_favorites')));
      await t.pump();
      await t.pump();
      expect(find.text("Couldn't save. Showing Favorites for now."), findsOneWidget);
      expect(find.textContaining('will open on'), findsNothing);

      fail = false;
      await t.tap(find.byKey(const ValueKey('streak_sort_card_favorites')));
      await t.pump();
      await t.pump();
      expect(find.text('Remembered. The app will open on Favorites next time.'), findsOneWidget);
      expect(find.textContaining("Couldn't save"), findsNothing);
    });
  });

  // ── 1. A save in flight is never read as a failure ──────────────────────
  group('the line while a save is out', () {
    const hint = 'Remembered. The app will open on Highest Streak next time.';
    const failedKnown =
        "Couldn't save. Showing Most Workouts for now. The app will open on Highest Streak next time.";

    Widget sheetApp(StreakSortController ctl) => _line(ctl);

    final statusBox = find.byKey(const ValueKey('streak_sort_status'));
    String? line(WidgetTester t) =>
        statusBox.evaluate().isEmpty ? null : t.widget<Text>(statusBox).data;
    Finder card(StreakSortMode m) => find.byKey(ValueKey('streak_sort_card_${m.name}'));

    /// The failure text must not be on screen at this point.
    void noFailure(WidgetTester t, String where) =>
        expect(line(t) ?? '', isNot(contains("Couldn't")), reason: where);

    testWidgets('a slow successful save: the old line holds, then Saving..., then Remembered; never a failure', (t) async {
      final pending = Completer<void>();
      final k = make(onWrite: (_, __) => pending.future);
      k.ctl.loaded('highestCurrent');
      await t.pumpWidget(sheetApp(k.ctl));
      expect(line(t), hint);

      await t.tap(card(StreakSortMode.favorites));
      await t.pump();
      noFailure(t, 'right after the tap');
      expect(line(t), hint); // the previous text, not a failure and not yet the new Remembered

      await t.pump(const Duration(milliseconds: 500));
      noFailure(t, '500 ms');
      expect(line(t), hint);

      await t.pump(const Duration(milliseconds: 150)); // 650 ms
      expect(line(t), 'Saving...');
      await t.pump(const Duration(milliseconds: 200));
      expect(k.ctl.statusIsFailure, isFalse);

      pending.complete();
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(line(t), 'Remembered. The app will open on Favorites next time.');
      expect(k.ctl.saving, isFalse);
    });

    testWidgets('a save that is quicker than the delay never shows Saving...', (t) async {
      final k = make(onWrite: (_, __) => Future<void>.delayed(const Duration(milliseconds: 300)));
      k.ctl.loaded('highestCurrent');
      await t.pumpWidget(sheetApp(k.ctl));

      await t.tap(card(StreakSortMode.mostWorkouts));
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 100));
        expect(line(t), isNot('Saving...'), reason: 'at ${(i + 1) * 100} ms');
        noFailure(t, 'at ${(i + 1) * 100} ms');
      }
      expect(line(t), 'Remembered. The app will open on Most Workouts next time.');
    });

    testWidgets('a failed save ends on the failure line, after Saving... if it was slow', (t) async {
      final k = make(onWrite: (_, __) async {
        await Future<void>.delayed(const Duration(milliseconds: 800));
        throw StateError('server error');
      });
      k.ctl.loaded('highestCurrent');
      await t.pumpWidget(sheetApp(k.ctl));

      await t.tap(card(StreakSortMode.mostWorkouts));
      await t.pump(const Duration(milliseconds: 400));
      noFailure(t, '400 ms');
      await t.pump(const Duration(milliseconds: 300)); // 700 ms
      expect(line(t), 'Saving...');
      await t.pump(const Duration(milliseconds: 200)); // 900 ms: it failed
      await t.pump(const Duration(milliseconds: 200));
      expect(line(t), failedKnown);
      expect(k.ctl.statusIsFailure, isTrue);
      expect(k.ctl.saving, isFalse);
    });

    testWidgets('a quick failure goes straight to the failure line', (t) async {
      final k = make(onWrite: (_, __) async => throw StateError('server error'));
      k.ctl.loaded('highestCurrent');
      await t.pumpWidget(sheetApp(k.ctl));
      await t.tap(card(StreakSortMode.mostWorkouts));
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(line(t), failedKnown);
    });

    testWidgets('rapid taps never flash the failure line; the newest tap owns the delay and the result', (t) async {
      final a = Completer<void>();
      final b = Completer<void>();
      final k = make(onWrite: (mode, _) =>
          mode == StreakSortMode.mostWorkouts ? a.future : b.future);
      k.ctl.loaded('highestCurrent');
      await t.pumpWidget(sheetApp(k.ctl));

      await t.tap(card(StreakSortMode.mostWorkouts)); // t = 0
      await t.pump(const Duration(milliseconds: 400));
      noFailure(t, 'before the second tap');
      await t.tap(card(StreakSortMode.favorites)); // t = 400
      await t.pump();
      noFailure(t, 'right after the second tap');
      expect(line(t), hint); // still the text from before either tap

      await t.pump(const Duration(milliseconds: 300)); // 300 ms after the second tap
      expect(line(t), hint); // the first tap's 600 ms has passed, but the newest one's has not
      noFailure(t, '700 ms');

      await t.pump(const Duration(milliseconds: 350)); // 650 ms after the second tap
      expect(line(t), 'Saving...');

      a.complete(); // the older save finishes late: it changes nothing
      await t.pump();
      expect(line(t), 'Saving...');
      noFailure(t, 'after the older result');

      b.complete();
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(line(t), 'Remembered. The app will open on Favorites next time.');
    });

    testWidgets('the older save failing late changes nothing while the newest is out', (t) async {
      final a = Completer<void>();
      final b = Completer<void>();
      final k = make(onWrite: (mode, _) =>
          mode == StreakSortMode.mostWorkouts ? a.future : b.future);
      k.ctl.loaded('highestCurrent');
      await t.pumpWidget(sheetApp(k.ctl));
      await t.tap(card(StreakSortMode.mostWorkouts));
      await t.tap(card(StreakSortMode.favorites));
      await t.pump();
      a.completeError(StateError('late failure'));
      await t.pump();
      noFailure(t, 'after the older failure');
      expect(k.ctl.failed, isFalse);
      b.complete();
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(line(t), 'Remembered. The app will open on Favorites next time.');
    });

    testWidgets('the saved value unknown: no line while saving, Saving... after the delay, then the result', (t) async {
      final pending = Completer<void>();
      final k = make(onWrite: (_, __) => pending.future); // never loaded: saved is unknown
      await t.pumpWidget(sheetApp(k.ctl));
      expect(line(t), isNull);

      await t.tap(card(StreakSortMode.favorites));
      await t.pump();
      expect(line(t), isNull); // nothing to keep, and nothing is claimed yet
      await t.pump(const Duration(milliseconds: 500));
      expect(line(t), isNull);
      await t.pump(const Duration(milliseconds: 150));
      expect(line(t), 'Saving...');

      pending.complete();
      await t.pump();
      await t.pump();
      expect(line(t), 'Remembered. The app will open on Favorites next time.');
    });

    testWidgets('the saved value unknown and the save fails: the short failure line', (t) async {
      final pending = Completer<void>();
      final k = make(onWrite: (_, __) => pending.future);
      await t.pumpWidget(sheetApp(k.ctl));
      await t.tap(card(StreakSortMode.favorites));
      await t.pump(const Duration(milliseconds: 700));
      expect(line(t), 'Saving...');

      pending.completeError(StateError('server error'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 200));
      expect(line(t), "Couldn't save. Showing Favorites for now.");
      expect(k.ctl.statusIsFailure, isTrue);
    });

    testWidgets('the delay is injectable: with a shorter one Saving... comes sooner', (t) async {
      final pending = Completer<void>();
      final ctl = StreakSortController(
          write: (_, __) => pending.future,
          report: (e, st, l) {},
          slowAfter: const Duration(milliseconds: 100));
      ctl.loaded('highestCurrent');
      await t.pumpWidget(sheetApp(ctl));
      await t.tap(card(StreakSortMode.mostWorkouts));
      await t.pump(const Duration(milliseconds: 50));
      expect(line(t), hint);
      await t.pump(const Duration(milliseconds: 100));
      expect(line(t), 'Saving...');
      pending.complete();
      await t.pump();
    });

    testWidgets('statusIsFailure is false while Saving... and while the previous line was not a failure', (t) async {
      final pending = Completer<void>();
      final k = make(onWrite: (_, __) => pending.future);
      k.ctl.loaded('highestCurrent');
      await t.pumpWidget(sheetApp(k.ctl));
      await t.tap(card(StreakSortMode.mostWorkouts));
      await t.pump();
      expect(k.ctl.statusIsFailure, isFalse);
      await t.pump(const Duration(milliseconds: 700));
      expect(k.ctl.statusLine, 'Saving...');
      expect(k.ctl.statusIsFailure, isFalse);
      pending.complete();
      await t.pump();
    });
  });

  // ── 2. A sort that gives the same order leaves the wheel alone ──────────
  group('streakSortChangesOrder', () {
    TeamStreak streak(String id, {int current = 0, int workouts = 0, int best = 0, bool coach = false, bool star = true}) =>
        TeamStreak(
          id: 's-$id',
          teamId: id,
          teamName: id,
          teamEmoji: 'x',
          currentStreak: current,
          longestStreak: best,
          totalWorkouts: workouts,
          bestStreak: best,
          lastWorkoutDate: null,
          isCoachMaxTeam: coach,
          isFavorite: star,
          members: const [],
          todayCheckIns: const [],
        );
    const hi = StreakSortMode.highestCurrent;
    const wo = StreakSortMode.mostWorkouts;
    const fa = StreakSortMode.favorites;
    const cu = StreakSortMode.custom;

    test('the same order is false: the sorts agree on who is first', () {
      final list = [
        streak('a', current: 9, workouts: 50, best: 20),
        streak('b', current: 5, workouts: 30, best: 12),
        streak('c', current: 1, workouts: 10, best: 4),
      ];
      expect(streakSortChangesOrder(list, hi, wo), isFalse);
      expect(streakSortChangesOrder(list, wo, fa), isFalse);
      expect(streakSortChangesOrder(list, hi, fa), isFalse);
    });

    test('a different order is true', () {
      final list = [
        streak('a', current: 9, workouts: 10, best: 20),
        streak('b', current: 5, workouts: 30, best: 12),
      ];
      expect(streakSortChangesOrder(list, hi, wo), isTrue); // a first, then b first
      expect(streakSortChangesOrder(list, wo, hi), isTrue);
    });

    // Six friends; the sorts agree on the first four and disagree on e and f.
    List<TeamStreak> six() => [
          streak('a', current: 9, workouts: 90, best: 9),
          streak('b', current: 8, workouts: 80, best: 8),
          streak('c', current: 7, workouts: 70, best: 7),
          streak('d', current: 6, workouts: 60, best: 6),
          streak('e', current: 5, workouts: 40, best: 5),
          streak('f', current: 4, workouts: 45, best: 4), // f ahead of e on workouts only
        ];

    test('a swap only below slot four is not a change: the wheel draws the same four', () {
      expect(streakSortChangesOrder(six(), hi, wo), isFalse);
      expect(streakSortChangesOrder(six(), wo, hi), isFalse);
    });

    test('a swap inside the top four is a change', () {
      final list = [
        streak('a', current: 9, workouts: 70, best: 9),
        streak('b', current: 8, workouts: 80, best: 8), // b ahead of a on workouts
        streak('c', current: 7, workouts: 60, best: 7),
        streak('d', current: 6, workouts: 50, best: 6),
        streak('e', current: 5, workouts: 40, best: 5),
      ];
      expect(streakSortChangesOrder(list, hi, wo), isTrue);
    });

    test('who takes the fourth slot counts: the fourth and the fifth swapping is a change', () {
      final list = [
        streak('a', current: 9, workouts: 90, best: 9),
        streak('b', current: 8, workouts: 80, best: 8),
        streak('c', current: 7, workouts: 70, best: 7),
        streak('d', current: 6, workouts: 40, best: 6),
        streak('e', current: 5, workouts: 50, best: 5), // e takes d's slot on workouts
      ];
      expect(streakSortChangesOrder(list, hi, wo), isTrue);
    });

    test('a streak entering the top four from below is a change', () {
      final list = [
        streak('a', current: 9, workouts: 90, best: 9),
        streak('b', current: 8, workouts: 80, best: 8),
        streak('c', current: 7, workouts: 70, best: 7),
        streak('d', current: 6, workouts: 60, best: 6),
        streak('e', current: 5, workouts: 99, best: 5), // fifth on streak, first on workouts
      ];
      expect(streakSortChangesOrder(list, hi, wo), isTrue);
    });

    test('fewer than four friends: every position is drawn, so a swap counts', () {
      final two = [
        streak('a', current: 9, workouts: 10, best: 9),
        streak('b', current: 5, workouts: 30, best: 5),
      ];
      expect(streakSortChangesOrder(two, hi, wo), isTrue);
      final three = [
        streak('a', current: 9, workouts: 90, best: 9),
        streak('b', current: 8, workouts: 70, best: 8),
        streak('c', current: 7, workouts: 80, best: 7), // c ahead of b on workouts
      ];
      expect(streakSortChangesOrder(three, hi, wo), isTrue);
      expect(streakSortChangesOrder(three, hi, hi), isFalse);
    });

    test('the wheel and the comparison read the same number of slots', () {
      expect(kWheelFriendSlots, 4);
    });

    test('ties: equal keys keep the input order, so tied sorts agree; a tie broken by the other key does not', () {
      final tied = [
        streak('a', current: 3, workouts: 7, best: 3),
        streak('b', current: 3, workouts: 7, best: 3),
        streak('c', current: 3, workouts: 7, best: 3),
      ];
      expect(streakSortChangesOrder(tied, hi, wo), isFalse);
      expect(streakSortChangesOrder(tied, wo, fa), isFalse);

      final brokenByOtherKey = [
        streak('a', current: 3, workouts: 1, best: 3),
        streak('b', current: 3, workouts: 9, best: 3), // tied on streak, ahead on workouts
      ];
      expect(streakSortChangesOrder(brokenByOtherKey, hi, wo), isTrue);
    });

    test('an empty list and a single streak never change order', () {
      expect(streakSortChangesOrder(const [], hi, wo), isFalse);
      expect(streakSortChangesOrder(const [], hi, cu), isFalse);
      final one = [streak('a', current: 2, workouts: 2, best: 2)];
      for (final from in StreakSortMode.values) {
        for (final to in StreakSortMode.values) {
          expect(streakSortChangesOrder(one, from, to), isFalse, reason: '${from.name} to ${to.name}');
        }
      }
    });

    test('the same sort is never a change', () {
      final list = [streak('a', current: 1), streak('b', current: 2)];
      for (final m in StreakSortMode.values) {
        expect(streakSortChangesOrder(list, m, m), isFalse);
      }
    });

    test('Coach Max is left out, as the wheel does: his place does not matter', () {
      final list = [
        streak('coach', current: 99, workouts: 99, best: 99, coach: true),
        streak('a', current: 9, workouts: 50, best: 20),
        streak('b', current: 5, workouts: 30, best: 12),
      ];
      expect(streakSortChangesOrder(list, hi, wo), isFalse);
      // Only the friends decide: with the order flipped for them, it changes.
      final flipped = [
        streak('coach', current: 99, workouts: 99, best: 99, coach: true),
        streak('a', current: 9, workouts: 10, best: 20),
        streak('b', current: 5, workouts: 30, best: 12),
      ];
      expect(streakSortChangesOrder(flipped, hi, wo), isTrue);
    });

    test('Custom keeps the stored order, so it differs from a sort only when that order does', () {
      final stored = [
        streak('b', current: 5, workouts: 30, best: 12),
        streak('a', current: 9, workouts: 50, best: 20),
      ];
      expect(streakSortChangesOrder(stored, cu, hi), isTrue); // stored b,a against sorted a,b
      final matching = [
        streak('a', current: 9, workouts: 50, best: 20),
        streak('b', current: 5, workouts: 30, best: 12),
      ];
      expect(streakSortChangesOrder(matching, cu, hi), isFalse);
    });
  });

  group('who climbs', () {
    TeamStreak streak(String id,
            {int days = 0, int workouts = 0, bool star = false, bool coach = false}) =>
        TeamStreak(
          id: 's-$id',
          teamId: id,
          teamName: id,
          teamEmoji: 'x',
          currentStreak: days,
          longestStreak: days,
          totalWorkouts: workouts,
          lastWorkoutDate: null,
          isCoachMaxTeam: coach,
          members: const [],
          todayCheckIns: const [],
          isFavorite: star,
        );
    String ids(List<TeamStreak> list) => list.map((s) => s.teamId).join(' ');

    // Twenty buddies: 0 to 19 days, the workouts the other way round.
    final twenty = [
      streak('coach', days: 99, workouts: 99, star: true, coach: true),
      for (var i = 0; i < 20; i++) streak('b$i', days: i, workouts: 100 - i, star: i % 3 == 0),
    ];

    test('Highest Streak and Most Workouts take the first four of twenty', () {
      expect(ids(wheelBuddies(twenty, StreakSortMode.highestCurrent)), 'b19 b18 b17 b16');
      expect(ids(wheelBuddies(twenty, StreakSortMode.mostWorkouts)), 'b0 b1 b2 b3');
    });

    test('Favorites: more than four starred gives the four longest', () {
      expect(ids(wheelBuddies(twenty, StreakSortMode.favorites)), 'b18 b15 b12 b9');
    });

    test('Favorites: fewer than four stay fewer, and nobody is made up', () {
      final list = [streak('a', days: 1, star: true), streak('b', days: 9), streak('c', days: 5, star: true)];
      expect(ids(wheelBuddies(list, StreakSortMode.favorites)), 'c a');
      expect(wheelBuddies([streak('a', days: 1)], StreakSortMode.favorites), isEmpty);
      expect(wheelBuddies(const [], StreakSortMode.favorites), isEmpty);
    });

    test('Profile\'s list with Favorites: the starred first, and everybody is there', () {
      final sorted = sortStreaks(twenty, StreakSortMode.favorites);
      expect(sorted, hasLength(20));
      expect(ids(sorted), startsWith('b18 b15 b12 b9 b6 b3 b0 b19 b17'));
    });

    test('the longest current streak is on top, whatever the filter\'s order', () {
      expect(ids(climbOrder(wheelBuddies(twenty, StreakSortMode.mostWorkouts))), 'b3 b2 b1 b0');
    });

    test('equal streaks keep the filter\'s order, also in a long list', () {
      final equal = [for (var i = 0; i < 60; i++) streak('b$i', days: 5, workouts: i)];
      expect(ids(climbOrder(wheelBuddies(equal, StreakSortMode.mostWorkouts))), 'b59 b58 b57 b56');
      expect(ids(climbOrder(wheelBuddies(equal, StreakSortMode.highestCurrent))), 'b0 b1 b2 b3');
    });

    test('Custom: the saved order first, a team that is gone is skipped', () {
      final list = [streak('a', days: 3), streak('b', days: 2), streak('c', days: 1)];
      expect(ids(inCustomOrder(list, ['c', 'gone', 'a'])), 'c a b');
      expect(ids(wheelBuddies(inCustomOrder(twenty, ['b7', 'b2']), StreakSortMode.custom)),
          'b7 b2 b0 b1');
    });

    test('a star changes the streak\'s star and nothing else', () {
      final before = streak('a', days: 3, workouts: 8);
      expect(before.starred(true).isFavorite, isTrue);
      expect(before.starred(true).starred(false).toSaved(), before.toSaved());
    });
  });

  group('the failure colour', () {
    test('is the muted coral', () {
      expect(kStreakSortFailColor, const Color(0xFFE5837A));
    });

  });
}
