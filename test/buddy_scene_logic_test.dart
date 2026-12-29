import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/home/buddy_scene_logic.dart';

BuddyFacts _b(String name,
        {bool starred = false, bool unread = false, int? message, int? together, int streak = 0}) =>
    (
      id: name,
      name: name,
      starred: starred,
      unread: unread,
      lastMessage: message == null ? null : DateTime(2026, 12, 29, message),
      lastTogether: together == null ? null : DateTime(2026, 12, together),
      streak: streak,
    );

List<String> _names(List<BuddyFacts> l) => [for (final b in l) b.name];

void main() {
  test('every stage boundary', () {
    for (final (count, stage) in const [
      (0, BuddyStage.none), //
      (1, BuddyStage.few), (5, BuddyStage.few),
      (6, BuddyStage.camp), (15, BuddyStage.camp),
      (16, BuddyStage.village), (50, BuddyStage.village),
      (51, BuddyStage.stars), (1000, BuddyStage.stars),
      (1001, BuddyStage.milkyWay),
    ]) {
      expect(BuddyStage.of(count), stage, reason: '$count');
    }
  });

  test('the named five: starred, newest message, longest streak, then the name', () {
    final all = [
      _b('zed', streak: 3),
      _b('Amy', streak: 3),
      _b('Long', streak: 90, unread: true, together: 29), // neither counts here
      _b('Old chat', message: 8, streak: 1),
      _b('New chat', message: 11),
      _b('Star', starred: true),
      _b('Star chat', starred: true, message: 7),
    ];
    final before = [...all];
    expect(_names(namedBuddies(all)), ['Star chat', 'Star', 'New chat', 'Old chat', 'Long']);
    expect(_names(namedBuddies(all, limit: 9)).skip(5), ['Amy', 'zed'], reason: 'capitals do not count');
    expect(all, before, reason: 'the list itself is not reordered');
    expect(namedBuddies([]), isEmpty);
  });

  test('the recent fifteen: unread, newest message, last together, then the name', () {
    final all = [
      _b('zed'),
      _b('Amy', streak: 90, starred: true), // neither counts here
      _b('Together', together: 28),
      _b('Together before', together: 20),
      _b('Chat', message: 11),
      _b('Unread old', unread: true, message: 6),
      _b('Unread new', unread: true, message: 9),
    ];
    expect(_names(recentBuddies(all)),
        ['Unread new', 'Unread old', 'Chat', 'Together', 'Together before', 'Amy', 'zed']);
    expect(recentBuddies([for (var i = 0; i < 40; i++) _b('B$i')]), hasLength(15));
  });
}
