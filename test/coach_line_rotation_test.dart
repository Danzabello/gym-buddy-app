import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/widgets/workout_checkin_sheet.dart';

void main() {
  const goal = 30;
  String at(Duration d, int seed) =>
      coachLineAt(d, goalMinutes: goal, seed: seed);

  test('the rotation interval is 7 minutes', () {
    expect(coachLineInterval, const Duration(minutes: 7));
  });

  test(
    'no line twice in a row across 20 rotations, before and after the goal',
    () {
      for (final seed in [0, 1, 7, 1764547200]) {
        for (final start in [Duration.zero, const Duration(minutes: goal)]) {
          String? last;
          for (var i = 0; i <= 20; i++) {
            final line = at(start + coachLineInterval * i, seed);
            expect(line, isNot(last), reason: 'seed $seed rotation $i');
            last = line;
          }
        }
      }
    },
  );

  test('a line holds for the whole interval and changes on its boundary', () {
    final first = at(Duration.zero, 3);
    expect(at(const Duration(minutes: 6, seconds: 59), 3), first);
    expect(at(const Duration(minutes: 7), 3), isNot(first));
  });

  test('the pool switches the moment the goal is reached', () {
    final before = at(const Duration(minutes: goal - 1, seconds: 59), 5);
    final after = at(const Duration(minutes: goal), 5);
    expect(kCoachLinesBefore, contains(before));
    expect(kCoachLinesAfter, contains(after));
  });

  test('after the goal the 7 minutes count from the goal', () {
    const g = Duration(minutes: goal);
    final first = at(g, 2);
    expect(at(g + const Duration(minutes: 6, seconds: 59), 2), first);
    expect(at(g + coachLineInterval, 2), isNot(first));
  });

  test('the same session time gives the same line (reopen, pause)', () {
    const t = Duration(minutes: 17, seconds: 12);
    expect(at(t, 99), at(t, 99));
  });
}
