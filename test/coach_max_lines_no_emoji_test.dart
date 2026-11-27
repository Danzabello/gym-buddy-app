import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the Coach Max line tables contain no emoji', () {
    final src = File('lib/services/coach_max_service.dart').readAsStringSync();
    // Everything after the MOTIVATIONAL MESSAGES header: the line tables.
    final tables = src.substring(src.indexOf('MOTIVATIONAL MESSAGES'));
    final emoji = RegExp(
        '[\u{1F000}-\u{1FAFF}☀-➿⭐⬆⭕⌚-⏿'
        '←-⇿⤴⤵️‍]',
        unicode: true);
    expect(emoji.allMatches(tables).map((m) => m.group(0)), isEmpty);
    // Guard against the slice going empty if the header is renamed.
    expect(tables, contains('_getFirstTimeMessages'));
  });
}
