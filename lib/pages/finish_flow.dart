import 'dart:async';

import 'package:flutter/material.dart';

import '../services/achievement_service.dart';
import '../services/coach_max_service.dart';
import '../services/handshake_service.dart';
import '../services/team_streak_service.dart';
import '../widgets/header_motion.dart';
import '../widgets/live_event_toast.dart';
import '../widgets/streak_complete_sheet.dart';
import '../widgets/workout_celebration.dart';
import '../widgets/workout_schedule_card.dart' show Person;

enum FinishResult { done, creditPending, failed }

/// The streak shared with one buddy, as read when the workout page opened.
typedef PairStreak = ({String streakId, int streak});

/// A buddy workout at Finish: the partner's user id, both players, and the
/// pair's streak before this finish (null: not known).
typedef FinishBuddy = ({String id, Person me, Person buddy, PairStreak? pair});

/// The partner of a real buddy workout, from a workout card, or null: another
/// person, not Coach Max, who confirmed ready and has not left. It is the test
/// finish_checkin_session (M6a) uses to credit them with this finish, so the
/// shared streak moves for both of them.
String? buddyWorkoutPartner(Map<String, dynamic> w) {
  final id = (w['other_person'] as Map?)?['id'] as String?;
  if (id == null || id == CoachMaxService.coachMaxId) return null;
  final mine = w['i_am_creator'] == true;
  final ready = w[mine ? 'buddy_ready' : 'creator_ready'] == true;
  final left = w[mine ? 'buddy_cancelled' : 'creator_cancelled'] == true;
  return ready && !left ? id : null;
}

/// A player's frame colour on the buddy card: their equipped ring colour (the
/// shop's ring_color). The one place to switch to the avatar border colour.
Color? frameColour(Person p) => p.ring;

/// The buddy card's data once finish_checkin_session has answered: the shared
/// streak's new count, matched by streak id in its `teams`. The count ticks
/// only from a known value the server says moved up; no match hides it.
CelebrationBuddy celebrationBuddy(FinishBuddy b, Map<String, dynamic> res) {
  final pair = b.pair;
  final team = pair == null
      ? null
      : (res['teams'] as List? ?? const [])
            .whereType<Map>()
            .where((t) => t['streak_id'] == pair.streakId)
            .firstOrNull;
  final now = team?['new_streak'] as int?;
  final moved = now != null && team!['updated'] == true && now > pair!.streak;
  return CelebrationBuddy(
    id: b.id,
    avatarId: b.buddy.avatarId,
    colour: frameColour(b.buddy),
    myAvatarId: b.me.avatarId,
    myColour: frameColour(b.me),
    streak: now,
    streakBefore: moved ? pair.streak : null,
  );
}

/// The after-finish steps, so a test can swap them for fakes.
class FinishHooks {
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> finishResult) apply;
  final void Function(String type, int minutes) achievements;
  final Future<void> Function(BuildContext, String type, int minutes, String? buddy,
      CelebrationBuddy? pair, ({int? streak, int? before}) flame) celebrate;
  final Future<void> Function(BuildContext) streakSheet;
  const FinishHooks({
    required this.apply, required this.achievements, required this.celebrate, required this.streakSheet});

  static final live = FinishHooks(
    apply: TeamStreakService().applyFinishResult,
    achievements: (type, minutes) => unawaited(
        AchievementService().checkWorkoutAchievements(durationMinutes: minutes, workoutType: type)),
    celebrate: (c, type, minutes, buddy, pair, flame) => WorkoutCelebration.show(c,
        workoutType: type, duration: minutes, buddyName: buddy, buddy: pair,
        streak: flame.streak, streakBefore: flame.before),
    streakSheet: StreakCompleteSheet.show,
  );
}

/// complete_workout, then finish_checkin_session, then the old after-check-in
/// follow-ups (achievements, milestones, celebration, streak sheet). With
/// [completed] only the credit call is repeated (a cut-short earlier finish).
/// [buddy] (a real buddy workout) gives the buddy celebration. [streaksBefore]
/// (streak id to count, read when the page opened) lets the solo card's flame
/// tick up.
Future<FinishResult> finishWorkout(
  BuildContext context,
  HandshakeService svc, {
  required String id,
  required int minutes,
  bool completed = false,
  String type = 'Workout',
  String? name,
  FinishBuddy? buddy,
  Map<String, int>? streaksBefore,
  FinishHooks? hooks,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  void toast(String t) => messenger.showSnackBar(SnackBar(content: Text(t)));
  // The header keeps its old numbers until the celebration and the streak
  // sheet are gone. Taken before the first await, so the credit cannot beat it.
  final releaseHold = HeaderHold.instance.begin();
  try {
    final res = await svc.finish(id, minutes, alreadyCompleted: completed);
    // The server had nothing to credit (FIN-1): no celebration, leave as usual.
    final noop = finishNoopMessage(res);
    if (noop != null) {
      toast(noop);
      return FinishResult.done;
    }
    final h = hooks ?? FinishHooks.live;
    final r = await h.apply(res);
    if ((r['teams_updated'] as int? ?? 0) > 0) h.achievements(type, minutes);
    // Celebration, then the streak sheet, each until dismissed: the caller
    // only moves on (e.g. closes the page) after this returns.
    if (!completed && context.mounted) {
      await h.celebrate(context, type, minutes, name,
          buddy == null ? null : celebrationBuddy(buddy, res), longestStreak(res, streaksBefore));
    }
    if (r['break_cancelled'] == true) LiveEventToast.showBreakBack();
    if (r['partner_bonus_earned'] == true && context.mounted) await h.streakSheet(context);
    return FinishResult.done;
  } on CreditPending {
    toast('Workout saved, but your streak credit did not go through.');
    return FinishResult.creditPending;
  } catch (e) {
    final err = HandshakeError.from(e);
    toast(err.code == 'too_early' ? kTooEarlyToFinishMessage : err.message(name: name));
    return FinishResult.failed;
  } finally {
    releaseHold();
  }
}
