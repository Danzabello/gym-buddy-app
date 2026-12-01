import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../pages/schedule_deps.dart';
import '../services/handshake_service.dart';
import 'dart:async';
import 'dart:math';
import 'avatars/animated_coach_max.dart';
import 'avatars/coach_max_circle.dart';
import 'confirm_slide_sheet.dart';
import 'schedule_rows.dart' show otherPerson;
import 'header_motion.dart';
import '../theme/app_theme.dart';
import 'workout_history_sheet.dart' show workoutTypeIcon;
import 'workout_schedule_card.dart' show CardAction, Person;
import 'package:gym_buddy_app/utils/debug_logger.dart';
import 'package:gym_buddy_app/utils/run_once.dart';

/// Coach Max's lines before the goal.
const List<String> kCoachLinesBefore = [
  'Keep pushing! Every minute counts towards your streak.',
  'You\'re on fire! Stay strong and keep moving.',
  'Energy flows where focus goes. You got this!',
  'Champions are made when no one is watching.',
  'Give it 100%! Your future self will thank you.',
  'Launch yourself towards your goals!',
  'Stay focused. Every rep counts.',
  'Punch through! Strength awaits.',
  'You\'re a star in the making!',
  'Unleash the beast!',
];

/// Coach Max's lines once the goal is reached.
const List<String> kCoachLinesAfter = [
  'Goal reached! Amazing work!',
  'You crushed your goal!',
  'Royalty! Goal completed!',
  'Medal-worthy performance!',
  'Beast mode complete!',
  'Superstar! Goal smashed!',
];

/// The session goal in minutes. Never below 15: the server rejects
/// completions under 15 minutes (B-1).
int checkInGoalMinutes(int? planned) => max(planned ?? 30, 15);

/// Workout timer sheet for check-ins
/// Tracks workout duration based on user's selected goal
class WorkoutCheckInSheet extends StatefulWidget {
  final Future<bool> Function() onCheckInComplete;
  final String? workoutType;
  final String? workoutEmoji;
  final int? plannedDuration;

  const WorkoutCheckInSheet({
    super.key,
    required this.onCheckInComplete,
    this.workoutType,
    this.workoutEmoji,
    this.plannedDuration,
  });

  /// Show as a bottom sheet
  static Future<bool?> show(
    BuildContext context, {
    required Future<bool> Function() onCheckInComplete,
    String? workoutType,
    String? workoutEmoji,
    int? plannedDuration,
  }) async {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      isDismissible: true,
      enableDrag: true,
      backgroundColor: Colors.transparent,
      builder: (context) => WorkoutCheckInSheet(
        onCheckInComplete: onCheckInComplete,
        workoutType: workoutType,
        workoutEmoji: workoutEmoji,
        plannedDuration: plannedDuration,
      ),
    );
  }

  /// Static method to check if there's an active workout session
  /// Returns the session data if exists, null otherwise
  static Future<Map<String, dynamic>?> getActiveSession() async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) return null;

    try {
      final existing = await Supabase.instance.client
          .from('active_checkin_sessions')
          .select()
          .eq('user_id', userId)
          .maybeSingle();

      return existing;
    } catch (e) {
      debugLog('❌ Error checking active session: $e');
      return null;
    }
  }

  @override
  State<WorkoutCheckInSheet> createState() => _WorkoutCheckInSheetState();
}

/// The session side of the sheet: finds or starts the session row, keeps the
/// elapsed time, finishes and cancels. The look lives in [CheckInSheetView].
class _WorkoutCheckInSheetState extends State<WorkoutCheckInSheet>
    with WidgetsBindingObserver {
  DateTime? _workoutStartTime;
  Timer? _timer;
  bool _isCompleting = false;
  final _once = RunOnce();

  /// Session time; null until the session's start time is known. Only the
  /// parts of the view that show time listen, so a tick rebuilds no more.
  final _elapsed = ValueNotifier<Duration?>(null);

  int get _goalMinutes => checkInGoalMinutes(widget.plannedDuration);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkExistingWorkout();
  }

  @override
  void dispose() {
    _once.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _elapsed.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _timer?.cancel();
    } else if (state == AppLifecycleState.resumed) {
      if (_workoutStartTime != null) {
        _updateElapsedTime();
        _startTimer();
      }
    }
  }

  void _setStart(DateTime start) {
    _workoutStartTime = start;
    if (mounted) setState(() {}); // the view's line seed is the start time
    _updateElapsedTime();
  }

  Future<void> _checkExistingWorkout() async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) return;

    try {
      final existing = await Supabase.instance.client
          .from('active_checkin_sessions')
          .select()
          .eq('user_id', userId)
          .maybeSingle();

      if (existing != null && existing['started_at'] != null) {
        _setStart(DateTime.parse(existing['started_at']));
        _startTimer();
      } else {
        _startNewWorkout();
      }
    } catch (e) {
      debugLog('❌ Error checking existing workout: $e');
      _startNewWorkout();
    }
  }

  Future<void> _startNewWorkout() async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) return;

    // ✅ RACE GUARD: another flow (e.g. invite accept) may have just created
    // a session — adopt its start time instead of overwriting it
    try {
      final existing = await Supabase.instance.client
          .from('active_checkin_sessions')
          .select()
          .eq('user_id', userId)
          .maybeSingle();

      if (existing != null && existing['started_at'] != null) {
        _setStart(DateTime.parse(existing['started_at']));
        _startTimer();
        return;
      }
    } catch (e) {
      debugLog('⚠️ Race-guard check failed, starting fresh: $e');
    }

    _setStart(DateTime.now());

    try {
      // Save workout session WITH workout details for resume functionality
      await Supabase.instance.client.from('active_checkin_sessions').upsert({
        'user_id': userId,
        'started_at': _workoutStartTime!.toUtc().toIso8601String(), // ✅ ALWAYS UTC
        'workout_type': widget.workoutType,
        'workout_emoji': widget.workoutEmoji,
        'planned_duration': widget.plannedDuration,
      });
    } catch (e) {
      debugLog('❌ Error saving workout session: $e');
    }

    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      _updateElapsedTime();
    });
  }

  void _updateElapsedTime() {
    if (_workoutStartTime == null || !mounted) return;
    _elapsed.value = DateTime.now().difference(_workoutStartTime!);
  }

  Future<void> _completeCheckIn() async {
    if (_isCompleting) return;

    setState(() => _isCompleting = true);
    HapticFeedback.heavyImpact();

    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) {
      setState(() => _isCompleting = false);
      return;
    }

    // The header keeps its old numbers until the last popup after the credit
    // is gone. Taken before the sheet pops, so the credit cannot beat it.
    final releaseHold = HeaderHold.instance.begin();

    // ✅ Close the sheet IMMEDIATELY — don't wait for check-in to finish
    if (mounted) {
      Navigator.pop(context, true);
    }

    // ✅ Do the heavy check-in work in the background AFTER sheet is gone.
    // The session is cleared only afterwards: the server check-in reads its
    // start time to credit the day the workout started (and deletes it).
    try {
      await widget.onCheckInComplete();
    } catch (e) {
      debugLog('❌ Error completing check-in: $e');
    } finally {
      releaseHold();
    }

    try {
      await Supabase.instance.client
          .from('active_checkin_sessions')
          .delete()
          .eq('user_id', userId);
    } catch (e) {
      debugLog('❌ Error clearing session: $e');
    }
  }

  Future<void> _cancelWorkout() async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) return;

    // ✅ FIRST: Check if this is a buddy workout by looking for workout_id
    String? workoutId;
    bool isBuddyWorkout = false;

    try {
      final session = await Supabase.instance.client
          .from('active_checkin_sessions')
          .select('workout_id')
          .eq('user_id', userId)
          .maybeSingle();

      workoutId = session?['workout_id'];
      isBuddyWorkout = workoutId != null;
    } catch (e) {
      debugLog('⚠️ Could not check workout type: $e');
    }
    if (!mounted) return;

    // The buddy's name and my avatar for the sheet; plain fallbacks if the lookups fail.
    Person me = const Person();
    Person? buddy;
    String workout = widget.workoutType ?? 'Workout';
    try {
      me = await ScheduleDeps.live().loadMe();
      if (workoutId != null) {
        final w = (await HandshakeService().card(workoutId)).workout;
        if (w != null && w['other_person'] != null) {
          buddy = otherPerson(w);
          workout = '${w['workout_type'] ?? workout} with ${buddy.name}';
        }
      }
    } catch (e) {
      debugLog('⚠️ Could not load people for the cancel sheet: $e');
    }
    if (!mounted) return;

    final elapsed = _elapsed.value ?? Duration.zero;
    final ran = await showConfirmSlideSheet(
      context,
      action: isBuddyWorkout ? CardAction.leave : CardAction.abandon,
      workout: workout,
      me: me,
      buddy: buddy,
      progress: (elapsed.inSeconds / Duration(minutes: _goalMinutes).inSeconds).clamp(0.0, 1.0),
      run: () async {
        if (workoutId != null) {
          // Buddy workout: the server marks my side as left.
          await HandshakeService().leave(workoutId);
        } else {
          await Supabase.instance.client
              .from('active_checkin_sessions')
              .delete()
              .eq('user_id', userId);
        }
      },
    );
    if (ran && mounted) Navigator.pop(context, false);
  }

  @override
  Widget build(BuildContext context) {
    return CheckInSheetView(
      elapsed: _elapsed,
      goalMinutes: _goalMinutes,
      seed: (_workoutStartTime?.millisecondsSinceEpoch ?? 0) ~/ 1000,
      workoutType: widget.workoutType,
      completing: _isCompleting,
      onFinish: _completeCheckIn,
      onCancel: () => _once.run(_cancelWorkout),
    );
  }
}

/// The check-in sheet's look: Coach Max with his line, the workout, the timer,
/// Finish. Holds no session state, so a test can drive it with a fake clock
/// through [elapsed].
class CheckInSheetView extends StatefulWidget {
  const CheckInSheetView({
    super.key,
    required this.elapsed,
    required this.goalMinutes,
    required this.seed,
    required this.onFinish,
    required this.onCancel,
    this.workoutType,
    this.completing = false,
  });

  /// Session time; null while the session is still loading.
  final ValueListenable<Duration?> elapsed;
  final int goalMinutes;

  /// Fixed per session (its start time), so a reopened sheet shows the same
  /// line it showed before.
  final int seed;
  final String? workoutType;
  final bool completing;
  final VoidCallback onFinish;
  final VoidCallback onCancel;

  @override
  State<CheckInSheetView> createState() => _CheckInSheetViewState();
}

class _CheckInSheetViewState extends State<CheckInSheetView> {
  bool _reached = false;
  String? _line;

  @override
  void initState() {
    super.initState();
    widget.elapsed.addListener(_onTick);
    _absorb();
  }

  @override
  void didUpdateWidget(CheckInSheetView old) {
    super.didUpdateWidget(old);
    if (old.elapsed != widget.elapsed) {
      old.elapsed.removeListener(_onTick);
      widget.elapsed.addListener(_onTick);
    }
    _absorb();
  }

  @override
  void dispose() {
    widget.elapsed.removeListener(_onTick);
    super.dispose();
  }

  /// Takes the latest elapsed time into the state the sheet shows; true when
  /// that changed. A second tick alone changes nothing here.
  bool _absorb() {
    final e = widget.elapsed.value;
    if (e == null) return false;
    final reached = e.inMinutes >= widget.goalMinutes;
    final pool = reached ? kCoachLinesAfter : kCoachLinesBefore;
    final line = pool[(e.inSeconds ~/ 300) % pool.length];
    if (reached == _reached && line == _line) return false;
    _reached = reached;
    _line = line;
    return true;
  }

  void _onTick() {
    if (_absorb()) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final type = widget.workoutType?.trim() ?? '';

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.cardBackground,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: c.claySurfaceLight,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 14),
              _coachRow(c, onSurface),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(workoutTypeIcon(type), size: 16, color: c.subtleText),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      type.isEmpty ? 'WORKOUT' : type.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1,
                        color: c.subtleText,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ValueListenableBuilder<Duration?>(
                valueListenable: widget.elapsed,
                builder: (context, e, _) {
                  final d = e ?? Duration.zero;
                  return Text(
                    '${d.inMinutes.toString().padLeft(2, '0')}:'
                    '${(d.inSeconds % 60).toString().padLeft(2, '0')}',
                    style: TextStyle(
                      fontSize: 42,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -1,
                      color: onSurface,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  );
                },
              ),
              Text(
                _reached ? 'goal reached' : 'of ${widget.goalMinutes} min goal',
                style: TextStyle(fontSize: 12, color: c.subtleText),
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed:
                    (_reached && !widget.completing) ? widget.onFinish : null,
                child: const Text('Finish workout'),
              ),
              const SizedBox(height: 10),
              Text(
                'Timer runs in background. Close this and continue using the app!',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 11.5, color: c.subtleText),
              ),
              TextButton(
                onPressed: widget.onCancel,
                child: Text(
                  'Cancel Workout',
                  style: TextStyle(fontSize: 13, color: c.subtleText),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Coach Max (56 px, warn ring in progress, success at the goal) and his
  /// speech bubble. The bubble's height is fixed, so a new line never moves
  /// the layout.
  Widget _coachRow(AppColors c, Color onSurface) {
    return SizedBox(
      height: 62,
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: coachMaxCircleDecoration(context),
            foregroundDecoration: BoxDecoration(
              shape: BoxShape.circle,
              border:
                  Border.all(color: _reached ? c.success : c.warn, width: 2),
            ),
            child: const ClipOval(child: AnimatedCoachMax(size: 56)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Container(
              height: 62,
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
              decoration: BoxDecoration(
                color: c.claySurface,
                border: Border.all(color: c.claySurfaceLight),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(16),
                  topRight: Radius.circular(16),
                  bottomRight: Radius.circular(16),
                  bottomLeft: Radius.circular(4),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'COACH MAX',
                    style: TextStyle(
                      fontSize: 11,
                      height: 1.0,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.8,
                      color: c.subtleText,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Expanded(
                    child: ClipRect(
                      child: Align(
                        alignment: Alignment.topLeft,
                        child: Text(
                          _line ?? '',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            height: 1.15,
                            fontWeight: FontWeight.w700,
                            color: onSurface,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
