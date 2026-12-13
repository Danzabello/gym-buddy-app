import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/services/chat_cards.dart';

const _me = 'me';
const _sam = 'sam';
final _now = DateTime.utc(2026, 12, 9, 14, 30);
const _today = '2026-12-09', _yesterday = '2026-12-08';

Map<String, dynamic> _in(String user, String day, DateTime at) =>
    {'user_id': user, 'check_in_date': day, 'check_in_time': at.toIso8601String()};

Map<String, dynamic> _w(
  String id, {
  String from = _sam,
  String to = _me,
  String status = 'scheduled',
  String buddy = 'pending',
  Duration ahead = const Duration(hours: 4),
  Duration sentAgo = const Duration(hours: 1),
  bool creatorCancelled = false,
  bool buddyCancelled = false,
}) => {
  'id': id,
  'user_id': from,
  'buddy_id': to,
  'workout_type': 'Upper body',
  'planned_at': _now.add(ahead).toIso8601String(),
  'planned_duration_minutes': 60,
  'status': status,
  'buddy_status': buddy,
  'creator_cancelled': creatorCancelled,
  'buddy_cancelled': buddyCancelled,
  'created_at': _now.subtract(sentAgo).toIso8601String(),
};

List<ChatCard> _cards({
  int? streak = 14,
  List<Map<String, dynamic>> checkIns = const [],
  List<Map<String, dynamic>> events = const [],
  List<Map<String, dynamic>> workouts = const [],
}) => chatCards(
  me: _me,
  buddyId: _sam,
  now: _now,
  today: _today,
  streak: streak,
  checkIns: checkIns,
  events: events,
  workouts: workouts,
);

String _show(ChatCard c) => switch (c) {
  ChatCheckInCard(:final mine, :final meIn, :final buddyIn) => 'in ${mine ? 'me' : 'sam'} $meIn/$buddyIn',
  ChatBothInLine(:final streak) => 'both $streak',
  ChatStreakEndedLine(:final lost) => 'ended $lost',
  ChatTogetherLine() => '30',
  ChatInviteCard(:final id, :final sentByMe, :final accepted) => 'invite $id $sentByMe $accepted',
};

void main() {
  test('check-in cards show who was in as of each; both in today carries the streak', () {
    final c = _cards(checkIns: [
      _in(_sam, _today, DateTime.utc(2026, 12, 9, 9)),
      _in(_me, _today, DateTime.utc(2026, 12, 9, 8, 51)),
      _in('someone else', _today, DateTime.utc(2026, 12, 9, 10)),
    ]);
    expect(c.map(_show), ['in me true/false', 'in sam true/true', 'both 14']);
    expect(c.last.at, DateTime.utc(2026, 12, 9, 9), reason: 'at the later check-in');
  });

  test('yesterday: no card past 24 h, but its check-in still counts; plain "Both in"', () {
    final c = _cards(checkIns: [
      _in(_me, _yesterday, DateTime.utc(2026, 12, 8, 10)), // 28.5 h ago
      _in(_sam, _yesterday, DateTime.utc(2026, 12, 8, 16)),
    ]);
    expect(c.map(_show), ['in sam true/true', 'both null']);
  });

  test('both in past 24 h: no line', () {
    final c = _cards(checkIns: [
      _in(_me, _yesterday, DateTime.utc(2026, 12, 8, 9)),
      _in(_sam, _yesterday, DateTime.utc(2026, 12, 8, 10)),
    ]);
    expect(c, isEmpty);
  });

  test('30 days together only today, at exactly 30, with both in', () {
    final both = [
      _in(_me, _today, DateTime.utc(2026, 12, 9, 8)),
      _in(_sam, _today, DateTime.utc(2026, 12, 9, 9)),
    ];
    expect(_cards(streak: 30, checkIns: both).map(_show), ['in me true/false', 'in sam true/true', 'both 30', '30']);
    expect(_cards(streak: 31, checkIns: both).whereType<ChatTogetherLine>(), isEmpty);
    expect(_cards(streak: 30, checkIns: both.sublist(0, 1)).whereType<ChatTogetherLine>(), isEmpty);
  });

  test('streak ended within 24 h only', () {
    final c = _cards(events: [
      {'lost_streak': 14, 'created_at': _now.subtract(const Duration(hours: 3)).toIso8601String()},
      {'lost_streak': 9, 'created_at': _now.subtract(const Duration(hours: 30)).toIso8601String()},
    ]);
    expect(c.map(_show), ['ended 14']);
  });

  test('invites: pending or accepted with the time ahead; hidden otherwise; at the time sent', () {
    final c = _cards(workouts: [
      _w('old', sentAgo: const Duration(days: 3)),
      _w('mine', from: _me, to: _sam, buddy: 'accepted'),
      _w('declined', status: 'cancelled', buddy: 'declined'),
      _w('cant', buddy: 'accepted', buddyCancelled: true),
      _w('withdrawn', creatorCancelled: true),
      _w('past', ahead: const Duration(minutes: -1)),
      _w('other pair', from: 'someone else'),
    ]);
    expect(c.map(_show), ['invite old false false', 'invite mine true true']);
    expect(c.first.at, _now.subtract(const Duration(days: 3)));
    final i = c.last as ChatInviteCard;
    expect((i.type, i.minutes, i.plannedAt), ('Upper body', 60, _now.add(const Duration(hours: 4))));
  });

  test('no shared streak: invites only, nothing else breaks', () {
    expect(_cards(streak: null, workouts: [_w('a')]).map(_show), ['invite a false false']);
  });
}
