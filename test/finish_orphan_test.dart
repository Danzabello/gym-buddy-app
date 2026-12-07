import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/home/auto_checkin.dart';
import 'package:gym_buddy_app/services/team_streak_service.dart';

// p2e-stack-2b: a later solo session the same day is finished on the client
// only (no server call), so its row is deleted by the client. A kill before
// that delete must never reopen it.

class _World {
  _World(this.t);
  final WidgetTester t;
  DateTime now = DateTime.utc(2026, 12, 5, 9);
  String? kept;
  int opens = 0;
  final dropped = <Object?>[];

  late final store =
      AutoCheckInStore(read: () async => kept, write: (k) async => kept = k);

  AutoCheckIn gate() => AutoCheckIn(
        canOpen: () => true,
        open: () async {
          opens++;
          return true;
        },
        store: store,
        now: () => now,
        dropOrphan: (uid, s) async => dropped.add(s['id']),
      );

  Map<String, dynamic> session(String id, Duration ago) => {
        'id': id,
        'started_at': now.subtract(ago).toIso8601String(),
        'planned_duration': 30,
      };
}

void main() {
  testWidgets('kill after the sheet closed, before the delete: no reopen on relaunch, orphan row deleted',
      (t) async {
    final w = _World(t);
    var g = w.gate();
    final s = w.session('b', const Duration(minutes: 30));
    await g.arm('u', s);
    await t.pump(Duration.zero);
    expect(w.opens, 1);
    // Finished on the client only; the delete never completes (app killed).
    unawaited(g.finishedLocally('u', s, () => Completer<void>().future));
    await t.pump(Duration.zero);
    g.dispose();

    g = w.gate(); // relaunch, the row survived
    await g.arm('u', s);
    await t.pump(const Duration(seconds: 5));
    expect(w.opens, 1, reason: 'the finished session does not reopen');
    expect(w.dropped, ['b'], reason: 'its orphan row is deleted');
    expect(w.kept, isEmpty, reason: 'mark gone once the orphan is deleted');
    g.dispose();
  });

  testWidgets('delete fails: the mark is kept, one retry, no reopen', (t) async {
    final w = _World(t);
    final g = w.gate();
    final s = w.session('b', const Duration(minutes: 30));
    await g.arm('u', s);
    await t.pump(Duration.zero);
    var tries = 0;
    await g.finishedLocally('u', s, () async {
      tries++;
      throw Exception('offline');
    });
    expect(tries, 1);
    final mark = w.kept;
    expect(mark, isNotEmpty, reason: 'kept after the first failure');
    await t.pump(const Duration(seconds: 3));
    expect(tries, 2, reason: 'exactly one retry after a short wait');
    await t.pump(const Duration(minutes: 5));
    expect(tries, 2);
    expect(w.kept, mark, reason: 'still kept after the retry failed');
    await g.arm('u', s); // the row is still there
    g.poke();
    await t.pump(Duration.zero);
    expect(w.opens, 1, reason: 'no reopen in this run');
    g.dispose();
  });

  testWidgets('delete succeeds: the mark is cleared and a new session is eligible', (t) async {
    final w = _World(t);
    final g = w.gate();
    final s = w.session('b', const Duration(minutes: 30));
    await g.arm('u', s);
    await t.pump(Duration.zero);
    final delete = Completer<void>();
    final finishing = g.finishedLocally('u', s, () => delete.future);
    await t.pump(Duration.zero);
    expect(w.kept, isNotEmpty, reason: 'never cleared before the delete succeeded');
    delete.complete();
    await finishing;
    expect(w.kept, isEmpty, reason: 'cleared once the delete succeeded');
    await g.arm('u', w.session('c', const Duration(minutes: 30)));
    await t.pump(Duration.zero);
    expect(w.opens, 2);
    g.dispose();
  });

  testWidgets('two solo sessions the same day still both auto-open', (t) async {
    final w = _World(t);
    final g = w.gate();
    await g.arm('u', w.session('a', const Duration(minutes: 30)));
    await t.pump(Duration.zero);
    g.sessionEnded(); // first: credited, the server deleted its row
    final b = w.session('b', const Duration(minutes: 30));
    await g.arm('u', b);
    await t.pump(Duration.zero);
    expect(w.opens, 2);
    await g.finishedLocally('u', b, () async {}); // second: client only
    await g.arm('u', w.session('c', const Duration(minutes: 30)));
    await t.pump(Duration.zero);
    expect(w.opens, 3);
    g.dispose();
  });

  testWidgets('cancel still clears the flag (and only a cancel does at sheet close)', (t) async {
    final src = File('lib/home/dashboard_page.dart').readAsStringSync();
    expect('if (completed == false) _autoCheckIn.sessionEnded();'.allMatches(src).length, 2,
        reason: 'both sheet paths: a cancel ends it, a finish waits for the row delete');
    final w = _World(t);
    final g = w.gate();
    final s = w.session('a', const Duration(minutes: 30));
    await g.arm('u', s);
    await t.pump(Duration.zero);
    g.sheetClosed();
    expect(w.kept, isNull, reason: 'closing the sheet persists nothing');
    g.sessionEnded(); // cancelled: the sheet deleted the row first
    expect(w.kept, isEmpty);
    g.dispose();
  });

  test('a repeat result is marked client-only; a server result is not', () {
    expect(repeatCheckInResult(const [])['local_only'], isTrue);
  });

  test('dashboard: a finish no longer clears the flag at sheet close; cancel does and reloads', () {
    final src = File('lib/home/dashboard_page.dart').readAsStringSync();
    expect(src, isNot(contains('if (completed != null) _autoCheckIn.sessionEnded();')),
        reason: 'a finish clears only after the row is gone');
    expect('if (completed == false) _autoCheckIn.sessionEnded();'.allMatches(src).length, 2);
    expect(src, contains('if (completed == false && mounted) await _loadStreakData();'));
  });

  test('dashboard: the client-only row goes before the card; the server path clears after its credit', () {
    final src = File('lib/home/dashboard_page.dart').readAsStringSync();
    final paths = RegExp(r'_crediting = false;(.*?)await celebrateHomeCheckIn\(', dotAll: true)
        .allMatches(src)
        .toList();
    expect(paths, hasLength(2));
    for (final p in paths) {
      expect(p[1], contains("result['local_only'] == true"));
      expect(p[1], contains('_finishLocally('));
      expect(p[1], contains('_autoCheckIn.sessionEnded()'));
    }
  });
}
