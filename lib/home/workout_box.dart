import 'package:flutter/material.dart';

import '../utils/workout_time.dart';
import '../widgets/press_scale.dart';
import 'glass_card.dart';
import 'scene_colors.dart';

/// What the workout box shows, most important first.
enum WorkoutBoxState { active, invite, planned, nothing }

/// Picks it from [workouts], today's rows as the server sent them. [me] is my
/// user id.
({WorkoutBoxState state, Map<String, dynamic>? workout}) todaysWorkoutBox(
    List<Map<String, dynamic>> workouts, String? me) {
  for (final (state, matches) in <(WorkoutBoxState, bool Function(Map<String, dynamic>))>[
    (
      WorkoutBoxState.active,
      // Skip a workout whose MY side is cancelled (same rule as get_workout_card).
      (w) =>
          w['status'] == 'in_progress' &&
          (w['user_id'] == me ? w['creator_cancelled'] : w['buddy_cancelled']) != true,
    ),
    (
      WorkoutBoxState.invite,
      // An invite its sender cancelled keeps the buddy status 'pending'.
      (w) => w['buddy_id'] == me && w['buddy_status'] == 'pending' && w['status'] == 'scheduled',
    ),
    (WorkoutBoxState.planned, (w) => w['status'] == 'scheduled'),
  ]) {
    for (final w in workouts) {
      if (matches(w)) return (state: state, workout: w);
    }
  }
  return (state: WorkoutBoxState.nothing, workout: null);
}

/// The left one of Home's two boxes: today's workout.
class WorkoutBox extends StatelessWidget {
  const WorkoutBox({
    super.key,
    required this.state,
    required this.workout,
    required this.loaded,
    required this.now,
    required this.onContinue,
    required this.onAnswer,
    required this.onView,
    required this.onPlan,
  });

  final WorkoutBoxState state;
  final Map<String, dynamic>? workout;

  /// False when today's workouts are not known: then it does not say there are
  /// no invites.
  final bool loaded;
  final DateTime now;
  final VoidCallback onContinue;
  final void Function({required bool accept}) onAnswer;
  final VoidCallback onView;
  final VoidCallback onPlan;

  static const height = 56.0;
  static const radius = BorderRadius.all(Radius.circular(20));

  @override
  Widget build(BuildContext context) {
    final type = workout?['workout_type'] as String? ?? 'Workout';
    // The server's moment, not workout_time: that is the sender's own clock.
    final at = DateTime.tryParse(workout?['planned_at'] as String? ?? '');
    final when = at == null ? 'Today' : whenText(at, now).replaceFirst(' ', ', ');
    switch (state) {
      case WorkoutBoxState.active:
        return _button(Icons.fitness_center_rounded, 'In progress', type,
            '$type workout, in progress. Continue', onContinue);
      case WorkoutBoxState.planned:
        return _button(Icons.fitness_center_rounded, when, type,
            'Planned workout: $type. $when. Open Schedule', onView);
      case WorkoutBoxState.nothing:
        final small = loaded ? 'No invites today' : "Couldn't load";
        return _button(Icons.add_rounded, small, 'Plan workout', '$small. Plan workout', onPlan,
            dashed: true);
      case WorkoutBoxState.invite:
        final name = (workout?['creator'] as Map?)?['display_name'] as String? ?? 'Someone';
        final what = at == null ? type : '$type, ${when.replaceFirst('Today, ', '')}';
        return GlassCard(
          radius: radius,
          edge: SceneColors.inviteEdge,
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          child: Row(
            children: [
              Expanded(
                child: Semantics(
                  container: true,
                  excludeSemantics: true,
                  label: '$name invites you. $what',
                  child: BoxText(small: name, smallEnd: ' invites you', bold: what),
                ),
              ),
              _answer(Icons.close_rounded, 'Decline', accept: false),
              _answer(Icons.check_rounded, 'Accept', accept: true),
            ],
          ),
        );
    }
  }

  Widget _button(IconData icon, String small, String bold, String label, VoidCallback onTap,
          {bool dashed = false}) =>
      Semantics(
        container: true,
        excludeSemantics: true,
        button: true,
        label: label,
        onTap: onTap,
        child: PressScale(
          onTap: onTap,
          child: GlassCard(
            radius: radius,
            dashed: dashed,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: ConstrainedBox(
              // Also when a line has shrunk.
              constraints: const BoxConstraints(minHeight: height - 16),
              child: Row(
                children: [
                  Icon(icon, size: 24, color: SceneColors.cream),
                  const SizedBox(width: 8),
                  Expanded(child: BoxText(small: small, bold: bold)),
                ],
              ),
            ),
          ),
        ),
      );

  Widget _answer(IconData icon, String label, {required bool accept}) {
    void onTap() => onAnswer(accept: accept);
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: true,
      label: label,
      onTap: onTap,
      child: PressScale(
        onTap: onTap,
        child: Container(
          width: 48,
          height: 48,
          decoration: accept
              ? const BoxDecoration(
                  color: SceneColors.cream,
                  borderRadius: BorderRadius.all(Radius.circular(16)),
                )
              : null,
          child: Icon(icon, size: 24, color: accept ? SceneColors.onButton : SceneColors.cream),
        ),
      ),
    );
  }
}

/// The two lines in a box: a small one, and a bold one below it. Each stays on
/// one line: it shrinks to 80 % at most, then it is cut. [smallEnd] is never
/// cut.
class BoxText extends StatelessWidget {
  const BoxText({super.key, required this.small, this.smallEnd, required this.bold});

  final String small;
  final String? smallEnd;
  final String bold;

  // No letter spacing, as in the mockup: Material's own would not fit.
  static const _small =
      TextStyle(color: SceneColors.softText, fontSize: 12, height: 16 / 12, letterSpacing: 0);
  static const _bold = TextStyle(
      color: SceneColors.cream,
      fontSize: 16,
      height: 24 / 16,
      letterSpacing: 0,
      fontWeight: FontWeight.bold);

  static Widget _line(Widget text) => LayoutBuilder(
        builder: (_, room) => FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: room.maxWidth / 0.8),
            child: text,
          ),
        ),
      );

  static Text _text(String text, TextStyle style) =>
      Text(text, style: style, maxLines: 1, overflow: TextOverflow.ellipsis);

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (smallEnd case final end?)
            Row(children: [
              Flexible(child: _text(small, _small)),
              Text(end, style: _small, maxLines: 1),
            ])
          else
            _line(_text(small, _small)),
          _line(_text(bold, _bold)),
        ],
      );
}
