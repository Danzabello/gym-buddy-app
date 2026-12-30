import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/services/chat_cards.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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

  test('invites: pending or accepted until 15 minutes after their time; hidden otherwise; at the time sent', () {
    final c = _cards(workouts: [
      _w('old', sentAgo: const Duration(days: 3)),
      _w('mine', from: _me, to: _sam, buddy: 'accepted'),
      _w('declined', status: 'cancelled', buddy: 'declined'),
      _w('cant', buddy: 'accepted', buddyCancelled: true),
      _w('withdrawn', creatorCancelled: true),
      _w('buddy removed', status: 'cancelled'),
      _w('buddy removed, accepted', status: 'cancelled', buddy: 'accepted'),
      _w('past', ahead: const Duration(minutes: -15, seconds: -1)),
      _w('past, accepted', buddy: 'accepted', ahead: const Duration(hours: -1)),
      _w('other pair', from: 'someone else'),
    ]);
    expect(c.map(_show), ['invite old false false', 'invite mine true true']);
    expect(c.first.at, _now.subtract(const Duration(days: 3)));
    final i = c.last as ChatInviteCard;
    expect((i.type, i.minutes, i.plannedAt), ('Upper body', 60, _now.add(const Duration(hours: 4))));
  });

  test('an invite for now shows: its time, a whole minute, is already past', () {
    final c = _cards(workouts: [
      _w('sent', from: _me, to: _sam, ahead: const Duration(seconds: -30), sentAgo: const Duration(seconds: 2)),
      _w('got', buddy: 'accepted', ahead: const Duration(minutes: -15), sentAgo: const Duration(seconds: 1)),
    ]);
    expect(c.map(_show), ['invite sent true false', 'invite got false true']);
  });

  test('no shared streak: invites only, nothing else breaks', () {
    expect(_cards(streak: null, workouts: [_w('a')]).map(_show), ['invite a false false']);
  });

  group('loadChatCards requests', () {
    late List<Uri> calls;
    SupabaseClient client(Map<String, Object> rows) => SupabaseClient(
      'https://example.supabase.co',
      'anon',
      httpClient: MockClient((req) async {
        calls.add(req.url);
        return http.Response(jsonEncode(rows[req.url.pathSegments.last] ?? []), 200,
            request: req, headers: {'content-type': 'application/json; charset=utf-8'});
      }),
    );
    setUp(() => calls = []);
    Uri to(String table) => calls.singleWhere((u) => u.pathSegments.last == table);

    test('the pair streak, my events for the team, and our workouts both ways', () async {
      final cards = await loadChatCards(
        buddyId: _sam,
        streakId: 's1',
        teamId: 't1',
        now: _now,
        userId: _me,
        client: client({
          'daily_team_checkins': [
            _in(_me, _today, DateTime.utc(2026, 12, 9, 8)),
            _in(_sam, _today, DateTime.utc(2026, 12, 9, 9)),
          ],
          'team_streaks': [
            {'current_streak': 30},
          ],
          'workouts': [_w('a')],
        }),
      );
      final since = _now.subtract(const Duration(hours: 48)).toIso8601String();
      final c = to('daily_team_checkins').queryParameters;
      expect(c['select'], 'user_id,check_in_date,check_in_time');
      expect((c['team_streak_id'], c['check_in_time']), ('eq.s1', 'gte.$since'));
      final e = to('streak_events').queryParameters;
      expect((e['select'], e['user_id'], e['team_id'], e['created_at']),
          ('lost_streak,created_at', 'eq.me', 'eq.t1', 'gte.$since'));
      expect(to('team_streaks').queryParameters['id'], 'eq.s1');
      final w = to('workouts').queryParameters;
      expect(w['status'], 'eq.scheduled');
      expect(w['or'], '(and(user_id.eq.me,buddy_id.eq.sam),and(user_id.eq.sam,buddy_id.eq.me))');
      expect(w['select'], contains('created_at'));
      expect(cards.map(_show), ['in me true/false', 'in sam true/true', 'both 30', '30', 'invite a false false']);
    });

    test('no shared streak: only the workouts request', () async {
      await loadChatCards(buddyId: _sam, now: _now, userId: _me, client: client({}));
      expect(calls.map((u) => u.pathSegments.last), ['workouts']);
    });
  });
}
