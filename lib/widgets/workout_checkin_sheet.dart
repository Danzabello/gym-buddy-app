import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../pages/schedule_deps.dart';
import '../services/coin_service.dart';
import 'coin_glyph.dart';
import '../services/handshake_service.dart';
import 'dart:async';
import 'dart:math';
import 'avatars/animated_coach_max.dart';
import 'avatars/coach_max_circle.dart';
import 'checkin_ripples.dart';
import 'confirm_slide_sheet.dart';
import 'schedule_rows.dart' show otherPerson;
import 'header_motion.dart';
import '../theme/app_theme.dart';
import 'workout_history_sheet.dart' show workoutTypeIcon;
import 'workout_schedule_card.dart' show CardAction, Person;
import 'package:gym_buddy_app/utils/debug_logger.dart';
import 'package:gym_buddy_app/utils/run_once.dart';

/// The AI disclosure under Coach Max's sheets; shared so the celebration
/// screen can say the same thing.
const kCoachMaxAiNote = 'Coach Max is an AI coach';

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

/// Coach Max says a new line every this much session time.
const coachLineInterval = Duration(minutes: 7);

/// The line Coach Max says [elapsed] into a session with [seed] (fixed per
/// session). A pure function of session time, like `pickCoachTip`: pausing or
/// reopening the sheet can neither repeat nor skip a line.
///
/// Before the goal it counts [coachLineInterval]s from the session start;
/// from the goal on it switches to the after-goal lines at once and counts
/// from the goal. Consecutive buckets step to the next line in the pool, so
/// the same line never shows twice in a row.
String coachLineAt(
  Duration elapsed, {
  required int goalMinutes,
  required int seed,
}) {
  final goal = Duration(minutes: goalMinutes);
  final reached = elapsed.inMinutes >= goalMinutes;
  final pool = reached ? kCoachLinesAfter : kCoachLinesBefore;
  final since = reached ? elapsed - goal : elapsed;
  final bucket = since.inSeconds ~/ coachLineInterval.inSeconds;
  return pool[(seed + bucket) % pool.length];
}

/// The coin preview is asked at most once in this long.
const kCoinRefreshGap = Duration(seconds: 20);

/// The session goal in minutes. Never below 15: the server rejects
/// completions under 15 minutes (B-1).
int checkInGoalMinutes(int? planned) => max(planned ?? 30, 15);

/// Workout timer sheet for check-ins
/// Tracks workout duration based on user's selected goal
class WorkoutCheckInSheet extends StatefulWidget {
  /// [elapsedMinutes] is the timer's reading when Finish was tapped.
  final Future<bool> Function(int elapsedMinutes) onCheckInComplete;
  final String? workoutType;
  final String? workoutEmoji;
  final int? plannedDuration;

  /// The streak shown now and once the goal is reached (see
  /// `checkInStreakPreview`); the same number when this check-in will not
  /// move it.
  final int streak;
  final int streakAtGoal;

  const WorkoutCheckInSheet({
    super.key,
    required this.onCheckInComplete,
    this.workoutType,
    this.workoutEmoji,
    this.plannedDuration,
    this.streak = 0,
    this.streakAtGoal = 0,
  });

  /// Show as a bottom sheet
  static Future<bool?> show(
    BuildContext context, {
    required Future<bool> Function(int elapsedMinutes) onCheckInComplete,
    String? workoutType,
    String? workoutEmoji,
    int? plannedDuration,
    int streak = 0,
    int streakAtGoal = 0,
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
        streak: streak,
        streakAtGoal: streakAtGoal,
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
  bool _coinsReady = false; // the session row exists on the server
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
        _markCoinsReady();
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
        _markCoinsReady();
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
        'started_at': _workoutStartTime!
            .toUtc()
            .toIso8601String(), // ✅ ALWAYS UTC
        'workout_type': widget.workoutType,
        'workout_emoji': widget.workoutEmoji,
        'planned_duration': widget.plannedDuration,
      });
    } catch (e) {
      debugLog('❌ Error saving workout session: $e');
    }

    _startTimer();
    _markCoinsReady();
  }

  void _markCoinsReady() {
    if (mounted && !_coinsReady) setState(() => _coinsReady = true);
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

    // Read before the pop: the sheet's state goes away with it.
    final start = _workoutStartTime;
    final elapsedMinutes = start == null
        ? widget.plannedDuration ?? 0
        : DateTime.now().difference(start).inMinutes;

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
      await widget.onCheckInComplete(elapsedMinutes);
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
      progress: (elapsed.inSeconds / Duration(minutes: _goalMinutes).inSeconds)
          .clamp(0.0, 1.0),
      run: () async {
        if (workoutId != null) {
          // Buddy workout: the server marks my side as left.
          await HandshakeService().leave(workoutId);
        } else {
          await Supabase.instance.client
              .from('active_checkin_sessions')
              .delete()
              .eq('user_id', userId);
          await recheckMyStreaks();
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
      streak: widget.streak,
      streakAtGoal: widget.streakAtGoal,
      completing: _isCompleting,
      loadCoins: CoinService().previewCheckinCoins,
      coinsReady: _coinsReady,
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
    this.streak = 0,
    this.streakAtGoal = 0,
    this.completing = false,
    this.loadCoins,
    this.coinsReady = false,
    this.now = DateTime.now,
  });

  /// Session time; null while the session is still loading.
  final ValueListenable<Duration?> elapsed;
  final int goalMinutes;

  /// Fixed per session (its start time), so a reopened sheet shows the same
  /// line it showed before.
  final int seed;
  final String? workoutType;
  final int streak;
  final int streakAtGoal;
  final bool completing;

  /// Asks the server what a Finish now would pay (null: unknown). Called once
  /// [coinsReady] is true, again at the goal moment and when the app comes
  /// back with the sheet open, never twice within [kCoinRefreshGap], never on
  /// the timer tick. Null: no preview, the plain coin tile.
  final Future<CoinPreview?> Function()? loadCoins;

  /// The session row exists on the server, so a preview can see it.
  final bool coinsReady;

  /// Wall clock for the refresh gap only (injected by tests).
  final DateTime Function() now;
  final VoidCallback onFinish;
  final VoidCallback onCancel;

  @override
  State<CheckInSheetView> createState() => _CheckInSheetViewState();
}

class _CheckInSheetViewState extends State<CheckInSheetView>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  CoinPreview? _coins;
  DateTime? _lastCoinAsk;
  bool _ready = false;
  bool _reached = false;
  bool _reduce = false;
  bool _flashed = false;
  bool _finishTapped = false;
  bool _foreground = true;
  String? _line;

  // One controller per effect. The goal moment is one effect: its parts run
  // on intervals of the same 1.4 s, and "already past the goal" is value 1.
  late final _open = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );
  late final _colon = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  );
  late final _float = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );
  late final _goal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  // The ring flash at the goal, once per open.
  late final _flash = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 840),
  );
  // The looping Finish pulse; only built once there is something to pulse.
  AnimationController? _pulse;
  late final _flame = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1300),
  );
  late final _breathe = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 7),
  );

  late final _openCurve = CurvedAnimation(
    parent: _open,
    curve: Curves.easeOutCubic,
  );
  late final _breatheCurve = CurvedAnimation(
    parent: _breathe,
    curve: Curves.easeInOut,
  );
  // Visible for the first half of each second, hidden for the second.
  late final _colonOpacity = ReverseAnimation(
    CurvedAnimation(parent: _colon, curve: const Threshold(0.5)),
  );
  // Goal-moment parts, as fractions of its 1.4 s.
  late final _tint = CurvedAnimation(
    parent: _goal,
    curve: const Interval(0, 600 / 1400, curve: Curves.easeInOut),
  );
  late final _hop = CurvedAnimation(
    parent: _goal,
    curve: const Interval(0, 350 / 1400),
  );
  late final _pop = CurvedAnimation(
    parent: _goal,
    curve: const Interval(0, 250 / 1400),
  );
  /// The ring's centre in the sheet, measured after layout, for the ripples.
  final _rippleCenter = ValueNotifier<Offset?>(null);
  final _sheetKey = GlobalKey();
  final _ringKey = GlobalKey();

  /// The sheet scrolls when it does not fit (large text, small screens).
  /// Finish never leaves the view: [_pin] shifts it onto the nearer edge of
  /// the scroll area while its own place is out of view.
  final _scroll = ScrollController();
  final _scrollKey = GlobalKey();
  final _finishKey = GlobalKey();
  final _pin = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    widget.elapsed.addListener(_onTick);
    _float.repeat(reverse: true);
    _scroll.addListener(_onScroll);
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
    _askCoins();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      _askCoins();
      // Back in view: from the first frame again, also after a Finish that
      // did not go through.
      if (!widget.completing) _finishTapped = false;
      _pulse?.value = 0;
    }
    _syncPulse();
  }

  /// One background preview call, unless one started under
  /// [kCoinRefreshGap] ago. Never awaited by the sheet; a failure is unknown.
  void _askCoins() {
    final load = widget.loadCoins;
    if (load == null || !widget.coinsReady) return;
    final now = widget.now();
    final last = _lastCoinAsk;
    if (last != null && now.difference(last) < kCoinRefreshGap) return;
    _lastCoinAsk = now;
    load().catchError((Object _) => null).then((p) {
      if (mounted) setState(() => _coins = p);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduce = MediaQuery.disableAnimationsOf(context);
    if (_reduce) {
      if (_open.isAnimating) _open.value = 1;
      if (_goal.isAnimating) _goal.value = 1;
      if (_flash.isAnimating) _flash.value = 1;
      if (_reached) _startFlash();
    }
    _absorb();
    _syncLoops();
  }

  @override
  void didUpdateWidget(CheckInSheetView old) {
    super.didUpdateWidget(old);
    if (old.elapsed != widget.elapsed) {
      old.elapsed.removeListener(_onTick);
      widget.elapsed.addListener(_onTick);
    }
    if (widget.coinsReady && !old.coinsReady) _askCoins();
    _absorb();
  }

  @override
  void dispose() {
    widget.elapsed.removeListener(_onTick);
    WidgetsBinding.instance.removeObserver(this);
    _pulse?.dispose();
    for (final c in [_open, _colon, _float, _goal, _flash, _flame, _breathe]) {
      c.dispose();
    }
    _rippleCenter.dispose();
    _scroll.dispose();
    _pin.dispose();
    super.dispose();
  }

  /// Takes the latest elapsed time into the state the sheet shows; true when
  /// that changed. A second tick alone changes nothing here.
  ///
  /// The first known time is the opening state, not a goal moment: elapsed
  /// jumps from nothing to a resumed session's real time, and a sheet that
  /// opens past the goal just shows the goal state.
  bool _absorb() {
    final e = widget.elapsed.value;
    if (e == null) return false;
    final reached = e.inMinutes >= widget.goalMinutes;
    final line = coachLineAt(
      e,
      goalMinutes: widget.goalMinutes,
      seed: widget.seed,
    );
    if (_ready && reached == _reached && line == _line) return false;
    if (!_ready) {
      _ready = true;
      _goal.value = reached ? 1 : 0;
      if (_reduce) {
        _open.value = 1;
        if (reached) _startFlash();
      } else {
        // Opened past the goal: the flash waits for the ring to draw in.
        _open.forward(from: 0).then((_) {
          if (mounted && _reached) _startFlash();
        });
      }
    } else if (reached && !_reached) {
      _reduce ? _goal.value = 1 : _goal.forward(from: 0);
      _startFlash();
      _askCoins(); // a buddy may have checked in meanwhile (+5)
    }
    _reached = reached;
    _line = line;
    _syncLoops();
    return true;
  }

  void _onTick() {
    if (_absorb()) setState(() {});
  }

  /// Starts or stops the looping effects for the current state. Under reduced
  /// motion only Coach Max's float runs.
  void _syncLoops() {
    void loop(AnimationController a, bool on, {bool reverse = true}) {
      if (!on) {
        a
          ..stop()
          ..value = 0;
      } else if (!a.isAnimating) {
        a.repeat(reverse: reverse);
      }
    }

    loop(_colon, !_reduce && _ready && !_reached, reverse: false);
    loop(_flame, !_reduce);
    loop(_breathe, !_reduce);
    _syncPulse();
  }

  /// The Finish pulse runs while the goal is reached, the app is in the
  /// foreground and Finish has not been tapped. Never under reduced motion.
  void _syncPulse() {
    final wanted = !_reduce && _reached;
    if (wanted) {
      _pulse ??= AnimationController(vsync: this, duration: kFinishPulse);
    }
    final pulse = _pulse;
    if (pulse == null) return;
    if (!wanted || !_foreground || _finishTapped) {
      pulse.value = 0; // also stops it
    } else if (!pulse.isAnimating) {
      pulse.repeat();
    }
  }

  /// Plays the ring flash once per open. Under reduced motion it goes
  /// straight to its end (nothing ticks).
  void _startFlash() {
    if (_flashed) return;
    _flashed = true;
    _reduce ? _flash.value = 1 : _flash.forward(from: 0);
  }

  /// A tap on Finish ends the pulse and the flash.
  void _onFinishTap() {
    _finishTapped = true;
    _flashed = true;
    _flash.value = 0;
    _syncPulse();
    widget.onFinish();
  }

  void _measureRing(Duration _) {
    if (!mounted) return;
    final ring = _ringKey.currentContext?.findRenderObject() as RenderBox?;
    final sheet = _sheetKey.currentContext?.findRenderObject() as RenderBox?;
    if (ring == null || sheet == null || !ring.attached || !sheet.attached) {
      return;
    }
    _rippleCenter.value = ring.localToGlobal(
      ring.size.center(Offset.zero),
      ancestor: sheet,
    );
  }

  void _onScroll() {
    _measureRing(Duration.zero);
    _measurePin();
  }

  /// How far Finish is shifted from its own place to stay [kFinishEdge] px
  /// inside the scroll area: 0 whenever its place is in view, which is always
  /// when the sheet fits.
  void _measurePin() {
    if (!mounted) return;
    final view = _scrollKey.currentContext?.findRenderObject() as RenderBox?;
    final own = _finishKey.currentContext?.findRenderObject() as RenderBox?;
    if (view == null || own == null || !view.attached || !own.attached) return;
    // The keyed box sits outside the shift, so this is Finish's own place.
    final top = own.localToGlobal(Offset.zero, ancestor: view).dy;
    final lowest = view.size.height - kFinishEdge - own.size.height;
    final at = top > lowest ? lowest : max(top, min(kFinishEdge, lowest));
    _pin.value = at - top;
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final type = widget.workoutType?.trim() ?? '';
    // Rotation or a text-size change moves the ring: depend on both, so the
    // sheet rebuilds and the ripples are re-centred after layout.
    MediaQuery.sizeOf(context);
    MediaQuery.textScalerOf(context);
    WidgetsBinding.instance.addPostFrameCallback(_measureRing);
    WidgetsBinding.instance.addPostFrameCallback((_) => _measurePin());

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.cardBackground,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Stack(
        key: _sheetKey,
        children: [
          Positioned.fill(
            child: CheckInRipples(
              center: _rippleCenter,
              shadow: c.shadowSoft24,
              glint: _tint.drive(
                ColorTween(
                  begin: c.warn.withValues(alpha: 0.11),
                  end: c.success.withValues(alpha: 0.14),
                ),
              ),
              breathe: _breatheCurve,
            ),
          ),
          SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // The handle stays put, so a drag on it still closes the
                // sheet when the rest scrolls.
                Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 14),
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: c.claySurfaceLight,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                // As tall as its content when that fits, so nothing moves
                // and nothing scrolls; otherwise it fills the rest.
                Flexible(
                  child: SingleChildScrollView(
                    key: _scrollKey,
                    controller: _scroll,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _coachRow(c, onSurface),
                          const SizedBox(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                workoutTypeIcon(type),
                                size: 16,
                                color: c.subtleText,
                              ),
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
                          _ring(c, onSurface),
                          const SizedBox(height: 14),
                          _tiles(c, onSurface),
                          const SizedBox(height: 14),
                          if (_reduce && _reached) ...[
                            Text(
                              'Goal reached',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: c.success,
                              ),
                            ),
                            const SizedBox(height: 6),
                          ],
                          // Finish paints over its footer, so when it is held
                          // in view the footer scrolls away beneath it.
                          _HitAllStack(
                            children: [
                              Padding(
                                padding: const EdgeInsets.only(
                                  top: kFinishHeight + 10,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'Timer runs in background. Close this and continue using the app!',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: c.subtleText,
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: widget.onCancel,
                                      child: Text(
                                        'Cancel Workout',
                                        style: TextStyle(
                                          fontSize: 13,
                                          color: c.subtleText,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Container(
                                      height: 1,
                                      width: double.infinity,
                                      color: c.claySurfaceLight,
                                    ),
                                    const SizedBox(height: 8),
                                    // Last in reading order, so screen readers reach it last.
                                    Text(
                                      kCoachMaxAiNote,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.3,
                                        color: c.subtleText,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Positioned(
                                top: 0,
                                left: 0,
                                right: 0,
                                child: _pinned(
                                  c,
                                  _FinishButton(
                                    enabled: _reached && !widget.completing,
                                    busy: widget.completing,
                                    onPressed: _onFinishTap,
                                    glow: !_reduce && _reached ? _pulse : null,
                                    outline: _reduce && _reached,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Finish at its own place, shifted by [_pin] when that is out of view.
  /// While it is held at an edge, a band of the sheet colour sits behind it
  /// (under the glow) so the content scrolls away beneath it.
  Widget _pinned(AppColors c, Widget finish) {
    return ValueListenableBuilder<double>(
      valueListenable: _pin,
      child: finish,
      // Keyed here: the shift is this box's own transform, so its position
      // in the sheet is Finish's own place.
      builder: (context, pin, finish) => Transform.translate(
        key: _finishKey,
        offset: Offset(0, pin),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            if (pin != 0)
              Positioned(
                left: -18,
                right: -18,
                top: pin < 0 ? -14 : -kFinishEdge,
                bottom: pin < 0 ? -kFinishEdge : -14,
                child: IgnorePointer(
                  child: DecoratedBox(
                    key: const ValueKey('checkin-finish-band'),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: pin < 0
                            ? Alignment.topCenter
                            : Alignment.bottomCenter,
                        end: pin < 0
                            ? Alignment.bottomCenter
                            : Alignment.topCenter,
                        colors: [
                          c.cardBackground.withValues(alpha: 0),
                          c.cardBackground,
                        ],
                        stops: const [0, 0.2],
                      ),
                    ),
                  ),
                ),
              ),
            finish!,
          ],
        ),
      ),
    );
  }

  /// The progress ring with the timer and its caption inside, and the goal
  /// moment's pulse and sparks behind it.
  Widget _ring(AppColors c, Color onSurface) {
    final digits = TextStyle(
      fontSize: 42,
      fontWeight: FontWeight.w900,
      letterSpacing: -1,
      height: 1.1,
      color: onSurface,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return SizedBox.square(
      key: _ringKey,
      dimension: 176,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          if (!_reduce && _reached)
            OverflowBox(
              maxWidth: 300,
              maxHeight: 300,
              child: RepaintBoundary(
                child: CustomPaint(
                  key: const ValueKey('checkin-burst'),
                  size: const Size.square(300),
                  painter: _BurstPainter(
                    t: _goal,
                    flash: _flash,
                    sparks: [
                      c.warn,
                      c.success,
                      Theme.of(context).colorScheme.primary,
                    ],
                    pulse: c.success,
                  ),
                ),
              ),
            ),
          RepaintBoundary(
            child: CustomPaint(
              key: const ValueKey('checkin-ring'),
              size: const Size.square(176),
              painter: CheckInRingPainter(
                elapsed: widget.elapsed,
                goalMinutes: widget.goalMinutes,
                draw: _openCurve,
                tint: _tint,
                track: c.claySurfaceLight,
                warn: c.warn,
                success: c.success,
              ),
            ),
          ),
          FadeTransition(
            opacity: _openCurve,
            // The timer and caption scale down only if taller than the ring.
            child: ConstrainedBox(
              constraints: BoxConstraints.loose(const Size.square(176)),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Only the digits listen to the clock; a tick repaints this box.
                    RepaintBoundary(
                      child: ValueListenableBuilder<Duration?>(
                        valueListenable: widget.elapsed,
                        builder: (context, e, _) {
                          final d = e ?? Duration.zero;
                          // Scales down inside the ring for long sessions.
                          return SizedBox(
                            width: 176 - 2 * CheckInRingPainter.stroke - 8,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    d.inMinutes.toString().padLeft(2, '0'),
                                    style: digits,
                                  ),
                                  FadeTransition(
                                    opacity: _colonOpacity,
                                    child: Text(':', style: digits),
                                  ),
                                  Text(
                                    (d.inSeconds % 60).toString().padLeft(
                                      2,
                                      '0',
                                    ),
                                    style: digits,
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    Text(
                      _reached
                          ? 'goal reached'
                          : 'of ${widget.goalMinutes} min goal',
                      style: TextStyle(fontSize: 12, color: c.subtleText),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Streak and coins. The coin tile shows the server's own preview for a
  /// Finish now (see [CheckInCoinTile]).
  Widget _tiles(AppColors c, Color onSurface) {
    final value = TextStyle(
      fontSize: 15,
      fontWeight: FontWeight.w900,
      color: onSurface,
    );
    final streak = _reached ? widget.streakAtGoal : widget.streak;
    final flame = AnimatedBuilder(
      animation: _flame,
      builder: (context, child) {
        final v = Curves.easeInOut.transform(_flame.value);
        return Transform.rotate(
          angle: v * 3 * pi / 180,
          child: Transform.scale(scale: 1 + 0.06 * v, child: child),
        );
      },
      child: Icon(Icons.local_fire_department_rounded, size: 22, color: c.warn),
    );
    return AnimatedBuilder(
      animation: _pop,
      builder: (context, child) =>
          Transform.scale(scale: 1 + 0.07 * sin(pi * _pop.value), child: child),
      child: Row(
        children: [
          Expanded(
            child: _tileBox(
              c,
              flame,
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSwitcher(
                    duration: _reduce
                        ? Duration.zero
                        : const Duration(milliseconds: 250),
                    layoutBuilder: (current, previous) => Stack(
                      alignment: Alignment.centerLeft,
                      children: [...previous, ?current],
                    ),
                    child: Text(
                      '$streak',
                      key: ValueKey('checkin-streak-$streak'),
                      style: value,
                    ),
                  ),
                  Text(
                    'day streak',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: c.subtleText),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: CheckInCoinTile(preview: _coins, reduceMotion: _reduce),
          ),
        ],
      ),
    );
  }

  /// Coach Max (56 px, warn ring in progress, success at the goal) and his
  /// speech bubble. The bubble's height is fixed, so a new line never moves
  /// the layout.
  Widget _coachRow(AppColors c, Color onSurface) {
    // 62 at 1x; taller with larger text so the label and two lines fit.
    final ts = MediaQuery.textScalerOf(context);
    final height = max(
      62.0,
      (20 + ts.scale(11) + 1 + 2 * ts.scale(13) * 1.15).ceilToDouble(),
    );
    return SizedBox(
      height: height,
      child: Row(
        children: [
          AnimatedBuilder(
            animation: Listenable.merge([_float, _goal]),
            builder: (context, child) {
              final f = Curves.easeInOut.transform(_float.value);
              final h = sin(pi * _hop.value);
              return Transform.translate(
                offset: Offset(0, -3 * f - 14 * h),
                child: Transform.scale(
                  scale: 1 + 0.06 * h,
                  child: Container(
                    width: 56,
                    height: 56,
                    decoration: coachMaxCircleDecoration(context),
                    foregroundDecoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Color.lerp(c.warn, c.success, _tint.value)!,
                        width: 2,
                      ),
                    ),
                    child: child,
                  ),
                ),
              );
            },
            child: const ClipOval(child: AnimatedCoachMax(size: 56)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Container(
              height: height,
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
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'COACH MAX',
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.0,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                        color: c.subtleText,
                      ),
                    ),
                  ),
                  const SizedBox(height: 1),
                  Expanded(
                    child: ClipRect(
                      // The old line rises 6 px and fades out while the new
                      // one comes up from 8 px below, 250 ms in all.
                      child: AnimatedSwitcher(
                        duration: _reduce
                            ? Duration.zero
                            : const Duration(milliseconds: 250),
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.topLeft,
                          children: [...previous, ?current],
                        ),
                        transitionBuilder: (child, anim) {
                          final incoming = child.key == ValueKey(_line);
                          return AnimatedBuilder(
                            animation: anim,
                            child: child,
                            builder: (context, child) => Opacity(
                              opacity: anim.value,
                              child: Transform.translate(
                                offset: Offset(
                                  0,
                                  (incoming ? 8 : -6) * (1 - anim.value),
                                ),
                                child: child,
                              ),
                            ),
                          );
                        },
                        child: Text(
                          _line ?? '',
                          key: ValueKey(_line),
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

/// The goal moment's ring pulse (a 3 px success ring growing 0.92 to 1.3 of
/// the progress ring while it fades) and ten sparks bursting from radius 80
/// to 135 while they shrink and fade. Paints nothing outside the moment.
class _BurstPainter extends CustomPainter {
  _BurstPainter({
    required this.t,
    required this.flash,
    required this.sparks,
    required this.pulse,
  }) : super(repaint: Listenable.merge([t, flash]));

  /// The goal moment (sparks); [flash] drives the ring flash.
  final Animation<double> t;
  final Animation<double> flash;
  final List<Color> sparks;
  final Color pulse;

  @override
  void paint(Canvas canvas, Size size) {
    final o = size.center(Offset.zero);
    final p = flash.value;
    if (p > 0 && p < 1) {
      final s = 0.92 + (1.3 - 0.92) * Curves.easeOut.transform(p);
      canvas.drawCircle(
        o,
        88 * s,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = pulse.withValues(alpha: 1 - p),
      );
    }
    final v = t.value;
    if (v <= 0 || v >= 1) return;
    final q = Curves.easeOutCubic.transform((v / 0.7).clamp(0.0, 1.0));
    if (q < 1) {
      final r = 80 + (135 - 80) * q;
      final dot = Paint();
      for (var i = 0; i < 10; i++) {
        final a = 2 * pi * i / 10;
        dot.color = sparks[i % sparks.length].withValues(alpha: 1 - q);
        canvas.drawCircle(o + Offset(cos(a), sin(a)) * r, 4 * (1 - q), dot);
      }
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) =>
      old.t != t ||
      old.flash != flash ||
      !listEquals(old.sparks, sparks) ||
      old.pulse != pulse;
}

/// A check-in tile: clay fill, lit edge, icon, then [body] (value over
/// caption).
Widget _tileBox(AppColors c, Widget icon, Widget body) => Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
      decoration: BoxDecoration(
        color: c.claySurface,
        border: Border.all(color: c.claySurfaceLight),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [icon, const SizedBox(width: 10), Expanded(child: body)],
      ),
    );

/// The coin tile: the server's preview of what a Finish now pays.
/// Unknown (loading, failed, no session, no teams): "Coins" over "on finish".
/// Known: "+N" over "on finish"; the daily limit and an already counted day
/// say so, dimmed, without "+0"; a day only the buddy can close says when the
/// coins come. Both lines shrink to fit one line each; they never wrap.
class CheckInCoinTile extends StatelessWidget {
  const CheckInCoinTile({super.key, this.preview, this.reduceMotion = false});

  final CoinPreview? preview;

  /// Swap at once instead of cross-fading.
  final bool reduceMotion;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final p = preview;
    final (top, caption, dim) = switch (p) {
      CoinPreview(:final total) when total > 0 => ('+$total', 'on finish', false),
      CoinPreview(reason: CoinPreviewReason.dailyLimit) =>
        ('Limit reached', 'today', true),
      CoinPreview(reason: CoinPreviewReason.alreadyCheckedIn) =>
        ('Already counted', 'today', true),
      CoinPreview(reason: CoinPreviewReason.dayNotClosed) =>
        ('Coins', 'when buddy is in', false),
      _ => ('Coins', 'on finish', false),
    };
    // Read as one phrase that always says "coins", also once "+N" shows.
    final spoken = switch (p) {
      CoinPreview(:final total) when total > 0 => '$total coins on finish',
      CoinPreview(reason: CoinPreviewReason.dailyLimit) =>
        'Coin limit reached today',
      CoinPreview(reason: CoinPreviewReason.alreadyCheckedIn) =>
        'Coins already counted today',
      _ => '$top $caption',
    };
    Widget line(String text, TextStyle style) => FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(text, maxLines: 1, softWrap: false, style: style),
        );
    return Semantics(
      container: true,
      label: spoken,
      child: ExcludeSemantics(
        child: _tileBox(
      c,
      const CoinGlyph(size: 22),
      AnimatedSwitcher(
        duration:
            reduceMotion ? Duration.zero : const Duration(milliseconds: 200),
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.centerLeft,
          children: [...previous, ?current],
        ),
        child: Column(
          key: ValueKey('checkin-coins-$top|$caption'),
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            line(
              top,
              TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w900,
                color: dim ? c.subtleText : onSurface,
              ),
            ),
            line(caption, TextStyle(fontSize: 11, color: c.subtleText)),
          ],
        ),
      ),
        ),
      ),
    );
  }
}

/// The check-in progress ring: a full track and the progress arc from twelve
/// o'clock, round caps. Repaints on its own when the clock ticks.
class CheckInRingPainter extends CustomPainter {
  CheckInRingPainter({
    required this.elapsed,
    required this.goalMinutes,
    required this.draw,
    required this.tint,
    required this.track,
    required this.warn,
    required this.success,
  }) : super(repaint: Listenable.merge([elapsed, draw, tint]));

  final ValueListenable<Duration?> elapsed;
  final int goalMinutes;

  /// Opening draw-in, 0 to 1 of the current progress.
  final Animation<double> draw;

  /// Arc colour, 0 = [warn] (below the goal) to 1 = [success].
  final Animation<double> tint;
  final Color track;
  final Color warn;
  final Color success;

  static const stroke = 12.0;

  Color get progressColor => Color.lerp(warn, success, tint.value)!;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, 2 * pi, false, p..color = track);
    final e = elapsed.value ?? Duration.zero;
    final progress =
        (e.inSeconds / (goalMinutes * 60)).clamp(0.0, 1.0) * draw.value;
    if (progress <= 0) return;
    canvas.drawArc(
      rect,
      -pi / 2,
      2 * pi * progress,
      false,
      p..color = progressColor,
    );
  }

  @override
  bool shouldRepaint(CheckInRingPainter old) =>
      old.elapsed != elapsed ||
      old.goalMinutes != goalMinutes ||
      old.draw != draw ||
      old.tint != tint ||
      old.track != track ||
      old.warn != warn ||
      old.success != success;
}

/// The Finish pulse at the goal, looping every [kFinishPulse]: two ripples
/// half a loop apart reach [kFinishRipple] px past the button as they fade,
/// over a glow that breathes behind it.
const kFinishPulse = Duration(milliseconds: 2000);
const kFinishRipple = 16.0;
const kFinishGlowBlur = 14.0;

const kFinishHeight = 54.0;

/// How far a held Finish stays inside the scroll area's edge; more than
/// [kFinishRipple], so a ripple is never cut.
const kFinishEdge = 18.0;

class FinishPulsePainter extends CustomPainter {
  FinishPulsePainter({required this.phase, required this.color})
    : super(repaint: phase);

  /// 0 to 1 of one loop. Nothing is painted while it is not running.
  final Animation<double> phase;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (!phase.isAnimating) return;
    final v = phase.value;
    final button = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(18),
    );

    // 22% to 60% and back once a loop.
    final breath = Curves.easeInOut.transform(1 - (2 * v - 1).abs());
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(6, 6, size.width - 6, size.height + 4),
        const Radius.circular(18),
      ),
      BoxShadow(
        color: color.withValues(alpha: 0.22 + 0.38 * breath),
        blurRadius: kFinishGlowBlur,
      ).toPaint(),
    );
    for (final offset in const [0.0, 0.5]) {
      final p = Curves.easeOut.transform((v + offset) % 1);
      // A band around the button, so the two never tint its face.
      canvas.drawDRRect(
        button.inflate(kFinishRipple * p),
        button,
        Paint()..color = color.withValues(alpha: 0.65 * (1 - p)),
      );
    }
  }

  @override
  bool shouldRepaint(FinishPulsePainter old) =>
      old.phase != phase || old.color != color;
}

/// A Stack whose children take taps outside its own box: a held Finish is
/// shifted out of it to stay in view (see `_pinned`).
class _HitAllStack extends Stack {
  const _HitAllStack({required super.children})
    : super(clipBehavior: Clip.none);

  @override
  RenderStack createRenderObject(BuildContext context) => _RenderHitAllStack(
    alignment: alignment,
    textDirection: textDirection ?? Directionality.maybeOf(context),
    fit: fit,
  );
}

class _RenderHitAllStack extends RenderStack {
  _RenderHitAllStack({super.alignment, super.textDirection, super.fit})
    : super(clipBehavior: Clip.none);

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      hitTestChildren(result, position: position);
}

/// Finish: the warm CTA, ink picked for the fill, dips to 96% while pressed.
class _FinishButton extends StatefulWidget {
  const _FinishButton({
    required this.enabled,
    required this.busy,
    required this.onPressed,
    this.glow,
    this.outline = false,
  });

  final bool enabled;
  final bool busy;
  final VoidCallback onPressed;

  /// After the goal: the pulse, drawn on a layer behind the button.
  final Animation<double>? glow;

  /// Reduced motion after the goal: a still outline instead of the pulse.
  final bool outline;

  @override
  State<_FinishButton> createState() => _FinishButtonState();
}

class _FinishButtonState extends State<_FinishButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final fill = c.streakOrange;
    final ink = c.readableForeground(fill);
    final radius = BorderRadius.circular(18);
    Widget button = AnimatedScale(
      scale: _pressed ? 0.96 : 1,
      duration: const Duration(milliseconds: 100),
      child: Opacity(
        opacity: widget.enabled || widget.busy ? 1 : 0.5,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: [
              BoxShadow(
                color: c.shadowSoft30,
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Semantics(
            container: true,
            button: true,
            enabled: widget.enabled,
            child: Material(
              color: fill,
              borderRadius: radius,
              child: InkWell(
                borderRadius: radius,
                onTap: widget.enabled ? widget.onPressed : null,
                onHighlightChanged: (v) => setState(() => _pressed = v),
                child: SizedBox(
                  height: kFinishHeight,
                  width: double.infinity,
                  child: Center(
                    child: widget.busy
                        ? SizedBox.square(
                            dimension: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: ink,
                            ),
                          )
                        : Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.flag_rounded, size: 20, color: ink),
                              const SizedBox(width: 8),
                              // Scales down to fit at large text sizes.
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    'Finish workout',
                                    style: TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: ink,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final glow = widget.glow;
    // One tree in every state, so the button never remounts mid-press. The
    // layers sit outside its box and take no taps.
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: glow == null
                ? const SizedBox.shrink()
                : RepaintBoundary(
                    child: CustomPaint(
                      key: const ValueKey('checkin-glow'),
                      painter: FinishPulsePainter(phase: glow, color: fill),
                    ),
                  ),
          ),
        ),
        Positioned.fill(
          left: -5,
          top: -5,
          right: -5,
          bottom: -5,
          child: IgnorePointer(
            child: widget.outline
                ? DecoratedBox(
                    key: const ValueKey('checkin-outline'),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(23),
                      border: Border.all(color: fill, width: 2),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ),
        button,
      ],
    );
  }
}
