import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// The two message lists are private to the sheet's State, so this reads the
// source like coach_max_lines_no_emoji_test.dart does.
void main() {
  final src = File('lib/widgets/workout_checkin_sheet.dart').readAsStringSync();
  final emoji = RegExp(
      '[\u{1F000}-\u{1FAFF}☀-➿⭐⬆⭕⌚-⏿'
      '←-⇿⤴⤵️‍]',
      unicode: true);
  final entry = RegExp(r"\(Icons\.(\w+_rounded), '((?:[^'\\]|\\.)*)'\),");

  List<RegExpMatch> list(String name, String next) {
    final a = src.indexOf('$name = [');
    final b = src.indexOf(next, a);
    if (a < 0) throw StateError('$name not found');
    return entry.allMatches(src.substring(a, b)).toList();
  }

  final before = list('_motivationalMessages', '_completedMessages');
  final after = list('_completedMessages', 'get _message');

  test('list sizes', () {
    expect(before.length, 10);
    expect(after.length, 6);
  });

  test('every entry has a rounded icon and non-empty emoji-free text', () {
    for (final m in [...before, ...after]) {
      expect(m.group(1), isNotEmpty);
      expect(m.group(2), isNotEmpty);
      expect(emoji.hasMatch(m.group(2)!), isFalse, reason: m.group(2));
    }
  });

  test('no emoji field is left on the lists', () {
    expect(src.contains("'emoji':"), isFalse);
  });
}
