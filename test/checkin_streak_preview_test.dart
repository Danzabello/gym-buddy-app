import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/services/team_streak_service.dart';

void main() {
  const me = 'me', buddy = 'buddy', max = 'coach';
  const today = '2026-12-01';
  final yesterday = DateTime(2026, 11, 30);

  TeamMember m(String id, {bool coach = false}) =>
      TeamMember(userId: id, displayName: id, isCoachMax: coach);

  TeamStreak team(
    int current, {
    DateTime? last,
    bool coach = false,
    List<String> checkedIn = const [],
  }) => TeamStreak(
    id: 's$current$coach',
    teamId: 't',
    teamName: 'T',
    teamEmoji: '',
    currentStreak: current,
    longestStreak: current,
    lastWorkoutDate: last,
    isCoachMaxTeam: coach,
    members: [m(me), coach ? m(max, coach: true) : m(buddy)],
    todayCheckIns: [
      for (final (i, id) in checkedIn.indexed)
        CheckInStatus(
          userId: id,
          displayName: id,
          checkInTime: DateTime(2026, 12, 1, 9),
          order: i + 1,
        ),
    ],
  );

  ({int now, int atGoal}) preview(
    List<TeamStreak> s, {
    Map<String, bool> onBreak = const {},
    bool checkedIn = false,
  }) => checkInStreakPreview(
    s,
    myId: me,
    onBreak: onBreak,
    checkedInToday: checkedIn,
    today: today,
  );

  test('Coach Max team moves up on my check-in alone', () {
    expect(preview([team(4, last: yesterday, coach: true)]), (
      now: 4,
      atGoal: 5,
    ));
  });

  test('buddy team waits for the buddy', () {
    expect(preview([team(4, last: yesterday)]), (now: 4, atGoal: 4));
    expect(
      preview([
        team(4, last: yesterday, checkedIn: [buddy]),
      ]),
      (now: 4, atGoal: 5),
    );
    expect(preview([team(4, last: yesterday)], onBreak: {buddy: true}), (
      now: 4,
      atGoal: 5,
    ));
  });

  test('already checked in today: unchanged', () {
    expect(preview([team(4, last: yesterday, coach: true)], checkedIn: true), (
      now: 4,
      atGoal: 4,
    ));
  });

  test('a gap since the last complete day: unchanged', () {
    expect(preview([team(4, last: DateTime(2026, 11, 28), coach: true)]), (
      now: 4,
      atGoal: 4,
    ));
  });

  test('a streak at 0 starts at 1', () {
    expect(preview([team(0, coach: true)]), (now: 0, atGoal: 1));
  });

  test('several teams: the highest, before and after', () {
    final s = [
      team(10, last: yesterday),
      team(9, last: yesterday, coach: true),
    ];
    expect(preview(s), (now: 10, atGoal: 10));
    expect(
      preview([
        team(3, last: yesterday),
        team(6, last: yesterday, coach: true),
      ]),
      (now: 6, atGoal: 7),
    );
  });

  test('no teams', () {
    expect(preview([]), (now: 0, atGoal: 0));
  });
}
