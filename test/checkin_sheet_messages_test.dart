import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/widgets/workout_checkin_sheet.dart';

void main() {
  final emoji = RegExp(
      '[\u{1F000}-\u{1FAFF}☀-➿⭐⬆⭕⌚-⏿'
      '←-⇿⤴⤵️‍]',
      unicode: true);

  test('list sizes', () {
    expect(kCoachLinesBefore.length, 10);
    expect(kCoachLinesAfter.length, 6);
  });

  test('every line is non-empty and emoji-free', () {
    for (final line in [...kCoachLinesBefore, ...kCoachLinesAfter]) {
      expect(line, isNotEmpty);
      expect(emoji.hasMatch(line), isFalse, reason: line);
    }
  });

  test('no line appears twice', () {
    final all = [...kCoachLinesBefore, ...kCoachLinesAfter];
    expect(all.toSet().length, all.length);
  });
}
