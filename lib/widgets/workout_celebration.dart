import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';
import '../services/coach_max_service.dart';
import 'avatars/animated_coach_max.dart';
import 'avatars/avatar_rig.dart';
import 'checkin_ripples.dart';
import 'streak_badge.dart';
import 'workout_checkin_sheet.dart' show kCoachMaxAiNote;
import 'workout_history_sheet.dart' show workoutTypeIcon;

/// Headline and gold icon for a workout of [minutes] (null: unknown).
({String label, IconData icon}) celebrationTier(int? minutes) {
  final m = minutes ?? 0;
  if (m >= 90) return (label: 'Beast Mode', icon: Icons.pets);
  if (m >= 60) return (label: 'Incredible', icon: Icons.fitness_center);
  if (m >= 45) {
    return (label: 'Awesome Work', icon: Icons.local_fire_department);
  }
  if (m >= 30) return (label: 'Great Job', icon: Icons.star);
  return (label: 'Nice Work', icon: Icons.thumb_up);
}

/// The solo card's milestone headline for [streak], or null on other days.
String? milestoneHeadline(int streak) => switch (streak) {
  7 => 'One week!',
  30 => 'One month!',
  100 => '100 days!',
  _ => null,
};

/// Room above Coach Max for the streak flame at its flare.
const double _kFlameRoom = 46;

/// How long the celebration stays before it dismisses itself.
const kCelebrationStay = Duration(seconds: 8);

/// The overlay's timeline in seconds. The drain bar runs to 8.3 s, so it
/// empties under the 400 ms exit that starts at [kCelebrationStay].
const double _kTimeline = 8.3;

/// The buddy variant's data: both players and the shared streak.
///
/// A null colour falls back to claySurfaceLight with no glow. A null [streak]
/// hides the badge number. A null [streakBefore], or one equal to [streak],
/// shows the count with no tick.
class CelebrationBuddy {
  const CelebrationBuddy({
    required this.id,
    this.avatarId,
    this.colour,
    this.myAvatarId,
    this.myColour,
    this.streak,
    this.streakBefore,
  });

  /// The buddy's user id. Coach Max's gives the solo card.
  final String id;
  final String? avatarId;
  final Color? colour;
  final String? myAvatarId;
  final Color? myColour;
  final int? streak;
  final int? streakBefore;
}

/// A celebration overlay shown when completing a workout
/// Usage: WorkoutCelebration.show(context, workoutType: 'Cardio', duration: 45, buddyName: 'John');
class WorkoutCelebration {
  static OverlayEntry? _entry;
  static GlobalKey<_CelebrationOverlayState>? _key;
  static Timer? _stay;
  static bool _isShowing = false;
  static Completer<void>? _done;

  /// True from [show] until [hide] or the auto-dismiss. False during the
  /// card's 400 ms exit.
  static bool get isShowing => _isShowing;

  /// Completes when the card on screen is dismissed, as [show]'s future does;
  /// null while there is none.
  static Future<void>? get dismissed => _done?.future;

  /// Show the celebration overlay. The future completes when it is dismissed
  /// (a tap, Continue or the [kCelebrationStay] auto-dismiss).
  ///
  /// [streak] (the longest active streak, solo card only) puts the number in
  /// Coach Max's antenna flame. It ticks up only from a [streakBefore] below
  /// it (the same server result); the flare and sparks play on every card.
  /// Only a real rise gives the 7/30/100 milestone headline, sparks and ring.
  static Future<void> show(
    BuildContext context, {
    required String workoutType,
    int? duration,
    String? buddyName,
    CelebrationBuddy? buddy,
    int? streak,
    int? streakBefore,
  }) {
    // Don't show if already showing
    if (_isShowing) return _done!.future;
    _isShowing = true;
    _done = Completer<void>();

    // Haptic feedback
    HapticFeedback.heavyImpact();

    final key = _key = GlobalKey<_CelebrationOverlayState>();
    late final OverlayEntry entry;
    // A tap or the timer dismisses its own entry only, never a later one.
    void dismiss() {
      if (identical(_entry, entry)) hide();
    }

    entry = _entry = OverlayEntry(
      builder: (context) => _CelebrationOverlay(
        key: key,
        workoutType: workoutType,
        duration: duration,
        buddyName: buddyName,
        streak: streak,
        streakBefore: streakBefore,
        // A Coach Max partner keeps the solo card (he is its hero).
        buddy: buddy?.id == CoachMaxService.coachMaxId ? null : buddy,
        onDismiss: dismiss,
        // Torn down without hide() (the overlay itself went away).
        onDispose: () {
          if (identical(_entry, entry)) _release();
        },
      ),
    );

    Overlay.of(context).insert(entry);
    _stay = Timer(kCelebrationStay, dismiss);
    return _done!.future;
  }

  /// Hide the celebration overlay. The card fades out, then removes itself.
  static void hide() {
    final entry = _entry;
    if (!_isShowing || entry == null) return;
    final card = _key?.currentState;
    _release();
    if (card != null) {
      card.leave(entry.remove);
    } else {
      entry.remove();
    }
  }

  /// Clears the state, cancels the timer and completes the future. The entry
  /// is left to the caller.
  static void _release() {
    _isShowing = false;
    _entry = null;
    _key = null;
    _stay?.cancel();
    _stay = null;
    _done?.complete();
    _done = null;
  }
}

class _CelebrationOverlay extends StatefulWidget {
  final String workoutType;
  final int? duration;

  /// Null: a solo workout, no buddy line. Blank: a buddy with no name.
  final String? buddyName;

  /// Non-null: the buddy variant (two players and the flame badge, no AI
  /// note) instead of Coach Max.
  final CelebrationBuddy? buddy;
  final int? streak;
  final int? streakBefore;
  final VoidCallback onDismiss;
  final VoidCallback onDispose;

  const _CelebrationOverlay({
    super.key,
    required this.workoutType,
    this.duration,
    this.buddyName,
    this.buddy,
    this.streak,
    this.streakBefore,
    required this.onDismiss,
    required this.onDispose,
  });

  @override
  State<_CelebrationOverlay> createState() => _CelebrationOverlayState();
}

class _CelebrationOverlayState extends State<_CelebrationOverlay>
    with TickerProviderStateMixin {
  /// The whole stay as one timeline: the entrance, the glow pulse and the
  /// drain bar are intervals of it, and only the widgets they move rebuild.
  late final _t = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: (_kTimeline * 1000).round()),
  );
  late final _exit = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
  );

  Animation<double> _at(
    double from,
    double to, [
    Curve curve = Curves.easeOut,
  ]) => CurvedAnimation(
    parent: _t,
    curve: Interval(from / _kTimeline, to / _kTimeline, curve: curve),
  );

  late final _scrimIn = _at(0, 0.2, Curves.linear);
  late final _cardIn = _at(0, 0.6, Curves.easeIn);
  late final _cardScale = _at(0, 0.6, Curves.elasticOut);
  // 0 to 1.18 to 1: an easeOutBack with the overshoot the mockup asks for.
  late final _pop = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 0.0,
        end: 1.18,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 60,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.18,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.easeInOut)),
      weight: 40,
    ),
  ]).animate(_at(1.0, 1.6, Curves.linear));
  late final _fx = _at(1.3, 1.6);
  late final _headline = _at(1.4, 1.9);
  // Subtitle, chips, buddy line, button, AI note: 60 ms apart, done by 2.3 s.
  late final _details = [
    for (var i = 0; i < 5; i++) _at(1.7 + 0.06 * i, 2.06 + 0.06 * i),
  ];
  late final _drain = _at(0.3, _kTimeline, Curves.linear);
  // Buddy variant: the players in, the badge up, then the 1.6 s beat (tilt,
  // hop, sparks); idle bob, ear flaps and the core's breath after it.
  late final _playersIn = _at(0.6, 1.2);
  late final _badgeIn = _at(1.0, 1.6);
  late final _tiltIn = _at(1.6, 1.9);
  late final _sparks = _at(1.6, 2.6, Curves.linear);
  late final _breathe = _t.drive(const _Wave(from: 1.0, period: 0.9));
  late final _exitFade = ReverseAnimation(
    CurvedAnimation(parent: _exit, curve: Curves.easeIn),
  );
  late final _exitScale = Tween(
    begin: 1.0,
    end: 0.96,
  ).animate(CurvedAnimation(parent: _exit, curve: Curves.easeIn));

  /// Coach Max's centre in the card, for the ripples: padding 26 + half of 130.
  final _rippleCenter = ValueNotifier<Offset?>(null);
  final _glint = ValueNotifier<Color?>(null);

  // Speaker party, one controller per effect. The sway runs each way in
  // 0.6 s, so one full sway takes 1.2 s.
  late final _sway = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );
  late final _swayCurve = CurvedAnimation(
    parent: _sway,
    curve: Curves.easeInOut,
  );
  late final _arcs = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  late final _eq = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  bool _started = false;
  bool _reduce = false;

  /// The solo card shows the streak flame.
  bool get _flame => widget.buddy == null && (widget.streak ?? 0) > 0;

  /// The streak went up in this check-in (both counts from the server).
  bool get _moved {
    final now = widget.streak, before = widget.streakBefore;
    return _flame && now != null && before != null && now > before;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _glint.value = AppColors.of(context).success.withValues(alpha: 0.14);
    // ponytail: reduced motion is read once; the card is up for 8 s.
    if (_started) return;
    _started = true;
    _reduce = MediaQuery.disableAnimationsOf(context);
    _t.forward();
    if (_reduce) return;
    if (widget.buddy == null) {
      _sway.repeat(reverse: true);
      _arcs.repeat();
      _eq.repeat();
    }
  }

  /// Plays the exit, then calls [remove].
  void leave(VoidCallback remove) {
    _exit.forward().then((_) {
      if (mounted) remove();
    });
  }

  @override
  void dispose() {
    widget.onDispose();
    for (final a in [_t, _exit, _sway, _arcs, _eq]) {
      a.dispose();
    }
    _rippleCenter.dispose();
    _glint.dispose();
    super.dispose();
  }

  /// Fades [child] in on [a], rising 8 px unless [slide] is false. Under
  /// reduced motion it is simply there.
  Widget _rise(Animation<double> a, Widget child, {bool slide = true}) {
    if (_reduce) return child;
    return FadeTransition(
      opacity: a,
      child: !slide
          ? child
          : AnimatedBuilder(
              animation: a,
              child: child,
              builder: (context, child) => Transform.translate(
                offset: Offset(0, 8 * (1 - a.value)),
                child: child,
              ),
            ),
    );
  }

  /// 0 to 1 through each 1.8 s glow pulse from 3.1 s; null before it.
  double? _glowAt() {
    final s = _t.value * _kTimeline - 3.1;
    return s < 0 ? null : (s % 1.8) / 1.8;
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final still = kAlwaysCompleteAnimation;
    return Material(
      type: MaterialType.transparency,
      child: FadeTransition(
        opacity: _exitFade,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onDismiss,
          child: Stack(
            children: [
              Positioned.fill(
                child: FadeTransition(
                  opacity: _scrimIn,
                  child: ColoredBox(
                    color: Theme.of(
                      context,
                    ).colorScheme.scrim.withAlpha(0x8A), // black54
                  ),
                ),
              ),
              Center(
                child: FadeTransition(
                  opacity: _cardIn,
                  child: ScaleTransition(
                    scale: _reduce ? still : _cardScale,
                    child: ScaleTransition(
                      scale: _reduce ? still : _exitScale,
                      child: _card(c),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _card(AppColors c) {
    final radius = BorderRadius.circular(24);
    return Container(
      margin: const EdgeInsets.all(32),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.cardBackground,
        borderRadius: radius,
        boxShadow: [
          BoxShadow(color: c.shadowSoft30, blurRadius: 20, spreadRadius: 5),
        ],
      ),
      // Over the ripples, so they never cover the edge.
      foregroundDecoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(color: c.claySurfaceLight),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, box) {
                // Solo: Coach Max's centre. Buddy: where the frames meet.
                _rippleCenter.value = Offset(
                  box.maxWidth / 2,
                  widget.buddy == null
                      ? 26 + (_flame ? _kFlameRoom : 0) + 65
                      : 26 + 98 * math.min(1.0, (box.maxWidth - 40) / 288),
                );
                return CheckInRipples(
                  center: _rippleCenter,
                  shadow: c.shadowSoft24,
                  glint: _glint,
                  breathe: kAlwaysDismissedAnimation,
                );
              },
            ),
          ),
          // The solo card scrolls when large text makes it taller than the
          // screen; the padding is inside, so the flame's flare is never cut.
          if (widget.buddy == null)
            SingleChildScrollView(
              clipBehavior: Clip.none,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 26, 20, 24),
                child: _content(c),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 26, 20, 24),
              child: _content(c),
            ),
          Positioned(
            left: 20,
            right: 20,
            bottom: 8,
            height: 3,
            child: CustomPaint(
              key: const ValueKey('celebration-drain'),
              painter: _DrainPainter(
                t: _drain,
                track: c.claySurfaceLight,
                fill: c.subtleText,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _content(AppColors c) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final tier = celebrationTier(widget.duration);
    final pair = widget.buddy != null;
    final milestone = _moved ? milestoneHeadline(widget.streak!) : null;
    final name = widget.buddyName?.trim();
    final buddyLine = pair
        ? 'You and your buddy kept the streak going.'
        : name == null
        ? null
        : 'Great workout with ${name.isEmpty ? 'your buddy' : name}. '
              'The streak keeps growing.';
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        pair ? _buddyHero(c) : _hero(c),
        const SizedBox(height: 14),
        _rise(
          _headline,
          Text.rich(
            TextSpan(
              text: milestone ?? tier.label,
              children: [
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Icon(tier.icon, size: 28, color: c.warn),
                  ),
                ),
              ],
            ),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w900,
              letterSpacing: -0.4,
              color: onSurface,
            ),
          ),
        ),
        const SizedBox(height: 4),
        _rise(
          _details[0],
          Text(
            milestone == null
                ? 'Workout completed'
                : '${widget.streak} day streak unlocked',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: c.subtleText,
            ),
          ),
        ),
        const SizedBox(height: 14),
        _rise(
          _details[1],
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              _chip(
                c,
                onSurface,
                workoutTypeIcon(widget.workoutType),
                widget.workoutType,
              ),
              if (widget.duration != null)
                _chip(c, onSurface, Icons.timer, '${widget.duration} min'),
            ],
          ),
        ),
        if (buddyLine != null) ...[
          const SizedBox(height: 12),
          _rise(_details[2], _buddyLine(c, onSurface, buddyLine)),
        ],
        const SizedBox(height: 18),
        _rise(
          _details[3],
          _reduce
              ? _ContinueButton(onPressed: widget.onDismiss)
              : AnimatedBuilder(
                  animation: _t,
                  builder: (context, _) => _ContinueButton(
                    onPressed: widget.onDismiss,
                    glow: _glowAt(),
                  ),
                ),
        ),
        // Coach Max is not on the buddy card, so neither is his note.
        if (!pair) ...[
          const SizedBox(height: 12),
          // Last in the card, so screen readers reach it last.
          _rise(_details[4], _aiNote(c), slide: false),
        ],
      ],
    );
  }

  static const _tilt = 6 * math.pi / 180;

  /// Two players, you on the left and your buddy mirrored on the right, each
  /// in a frame of their own colour, with the flame badge rising between the
  /// heads. 288x168 as on the board, scaled down (never clipped) where the
  /// card is narrower. Under reduced motion it is the final frame: happy,
  /// tilted, the final count, no sparks.
  Widget _buddyHero(AppColors c) {
    final b = widget.buddy!;
    final from = b.streakBefore;
    final ticks =
        !_reduce && b.streak != null && from != null && from != b.streak;
    final badge = StreakBadge.flame(
      key: const ValueKey('celebration-flame'),
      streak: b.streak ?? 0,
      showCount: b.streak != null,
      tickFrom: ticks ? from : null,
      celebrate: ticks && const {7, 30, 100}.contains(b.streak),
      startDelay: const Duration(milliseconds: 1600),
      breathe: _reduce ? null : _breathe,
    );
    final accent = Theme.of(context).colorScheme.primary;
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: SizedBox(
        width: 288,
        height: 168,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 20,
              top: 42,
              child: _player(c, b.myAvatarId, b.myColour, left: true),
            ),
            Positioned(
              right: 20,
              top: 42,
              child: _player(c, b.avatarId, b.colour, left: false),
            ),
            if (!_reduce)
              Positioned(
                left: 144,
                top: 98,
                child: CustomPaint(
                  key: const ValueKey('celebration-sparks'),
                  painter: _SparksPainter(
                    t: _sparks,
                    colors: [c.warn, c.success, accent],
                  ),
                ),
              ),
            Positioned(
              left: 112,
              top: 0,
              child: _reduce
                  ? badge
                  : FadeTransition(
                      opacity: _badgeIn,
                      child: AnimatedBuilder(
                        animation: _badgeIn,
                        child: badge,
                        builder: (context, child) => Transform.translate(
                          offset: Offset(0, 12 * (1 - _badgeIn.value)),
                          child: Transform.scale(
                            scale: 0.4 + 0.6 * _badgeIn.value,
                            child: child,
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  /// One player's 104 px frame with their rig's head in the happy pose. The
  /// frame colour is [colour] (claySurfaceLight and no glow when null).
  Widget _player(
    AppColors c,
    String? avatarId,
    Color? colour, {
    required bool left,
  }) {
    final rig = rigFor(avatarId);
    final who = left ? 'me' : 'buddy';
    final frame = Container(
      key: ValueKey('celebration-frame-$who'),
      width: 104,
      height: 104,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: rig.tint,
        border: Border.all(color: colour ?? c.claySurfaceLight, width: 3),
        boxShadow: colour == null
            ? null
            : [
                BoxShadow(
                  color: colour.withValues(alpha: 0.35),
                  blurRadius: 14,
                ),
              ],
      ),
    );
    // The buddy is mirrored, so the same clockwise tilt leans both heads in.
    Widget posed(Widget frame, RigPose pose) => Stack(
      alignment: Alignment.center,
      children: [
        frame,
        Transform.flip(
          flipX: !left,
          child: CustomPaint(
            key: ValueKey('celebration-head-$who'),
            size: const Size.square(90),
            painter: rig.painter(AvatarMood.happy, pose),
          ),
        ),
      ],
    );
    if (_reduce) return posed(frame, const RigPose(tilt: _tilt));
    final toCentre = left ? 1.0 : -1.0;
    return RepaintBoundary(
      child: FadeTransition(
        opacity: _playersIn,
        child: AnimatedBuilder(
          animation: _t,
          child: frame,
          builder: (context, frame) {
            final s = _t.value * _kTimeline;
            final inP = _playersIn.value;
            // One rig hop from 1.6 s, ears and mouth going once with it.
            final hp = (s - 1.6) / rig.hopSeconds;
            final hopping = hp > 0 && hp < 1;
            final once = hopping ? _Wave.at(hp, 1) : 0.0;
            // Then idle: a 3 px bob every 2.4 s, an ear flap every 3 s (the
            // buddy's half a beat later).
            final idle = s - 1.6 - rig.hopSeconds;
            final flap = idle > 0
                ? (idle + (left ? 0 : 1.5)) % 3.0
                : double.infinity;
            return Transform.translate(
              offset: Offset(
                -toCentre * 24 * (1 - inP),
                -10 * (hopping ? rig.hop(hp) : 0) -
                    (idle > 0 ? 3 * _Wave.at(idle, 2.4) : 0),
              ),
              child: Transform.scale(
                scale: 0.6 + 0.4 * inP,
                child: posed(
                  frame!,
                  RigPose(
                    ear: hopping
                        ? once
                        : (flap < 0.45 ? _Wave.at(flap, 0.45) : 0),
                    mouth: once,
                    tilt: _tilt * _tiltIn.value,
                    clock: s,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// Coach Max, 130 px, swaying with sound arcs off his ear plates, and the
  /// equaliser under him. Under reduced motion Coach Max alone, still in his
  /// happy pose (AnimatedCoachMax runs no ticker then), as on the dashboard
  /// and the check-in sheet: owner decision 2026-12-01.
  Widget _hero(AppColors c) {
    final streak = _flame ? widget.streak : null;
    final room = _flame ? _kFlameRoom : 0.0;
    if (_reduce) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(height: room),
          AnimatedCoachMax(size: 130, mood: CoachMaxMood.happy, streak: streak),
          const SizedBox(height: 6 + _EqualiserPainter.height),
        ],
      );
    }
    final accent = Theme.of(context).colorScheme.primary;
    final max = Padding(
      padding: EdgeInsets.only(top: room),
      child: SizedBox.square(
        dimension: 130,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            AnimatedCoachMax(
              size: 130,
              mood: CoachMaxMood.happy,
              speakerPulse: true,
              streak: streak,
              // The number ticks only on a rise the server confirmed. With
              // none (a later card the same day) it shows still; the flare
              // and sparks play on every card.
              previousStreak: _moved ? widget.streakBefore : null,
              streakMilestone:
                  _moved && kStreakFlameMilestones.contains(streak),
            ),
            Positioned.fill(
              child: FadeTransition(
                opacity: _fx,
                child: RepaintBoundary(
                  child: CustomPaint(
                    key: const ValueKey('celebration-arcs'),
                    painter: _ArcsPainter(t: _arcs, color: accent),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ScaleTransition(
          scale: _pop,
          child: AnimatedBuilder(
            animation: _swayCurve,
            child: max,
            builder: (context, child) {
              final v = _swayCurve.value * 2 - 1;
              return Transform.translate(
                offset: Offset(7 * v, 0),
                child: Transform.rotate(
                  angle: 6 * v * math.pi / 180,
                  alignment: Alignment.bottomCenter,
                  child: child,
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        FadeTransition(
          opacity: _fx,
          child: RepaintBoundary(
            child: CustomPaint(
              key: const ValueKey('celebration-equaliser'),
              size: const Size(
                _EqualiserPainter.width,
                _EqualiserPainter.height,
              ),
              painter: _EqualiserPainter(
                t: _eq,
                colors: [accent, c.success, c.warn],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _chip(AppColors c, Color onSurface, IconData icon, String label) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: c.claySurface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: c.claySurfaceLight),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: c.subtleText),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: onSurface,
                ),
              ),
            ),
          ],
        ),
      );

  Widget _buddyLine(AppColors c, Color onSurface, String text) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: c.claySurface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: c.claySurfaceLight),
    ),
    child: Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: c.claySurfaceLight,
            shape: BoxShape.circle,
          ),
          child: Icon(Icons.person, size: 20, color: c.subtleText),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: onSurface,
            ),
          ),
        ),
      ],
    ),
  );

  /// The same disclosure as the foot of the check-in sheet.
  Widget _aiNote(AppColors c) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(height: 1, width: double.infinity, color: c.claySurfaceLight),
      const SizedBox(height: 8),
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
  );
}

/// The orange Continue button; [glow] (0 to 1, null for none) is the pulse
/// ring around it.
class _ContinueButton extends StatelessWidget {
  const _ContinueButton({required this.onPressed, this.glow});

  final VoidCallback onPressed;
  final double? glow;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final fill = c.streakOrange;
    final radius = BorderRadius.circular(16);
    final g = glow;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: c.shadowSoft30,
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
          if (g != null)
            BoxShadow(
              color: fill.withValues(alpha: 0.55 * (1 - g)),
              spreadRadius: 10 * g,
            ),
        ],
      ),
      child: Semantics(
        container: true,
        button: true,
        child: Material(
          color: fill,
          borderRadius: radius,
          child: InkWell(
            onTap: onPressed,
            borderRadius: radius,
            child: SizedBox(
              height: 50,
              width: double.infinity,
              child: Center(
                child: Text(
                  'Continue',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: c.readableForeground(fill),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Three sound arcs per side off Coach Max's ear plates, in a 130 px frame:
/// each a 100 degree stroke facing outward, growing from 0.5x to 2.4x of 15 px
/// while it fades from 0.95 to 0, staggered by a third of the cycle.
class _ArcsPainter extends CustomPainter {
  _ArcsPainter({required this.t, required this.color}) : super(repaint: t);

  final Animation<double> t;
  final Color color;

  static const _left = Offset(17, 82);
  static const _right = Offset(113, 82);
  static const _sweep = 100 * math.pi / 180;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 130;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 3; i++) {
      final p = Curves.easeOut.transform((t.value + i / 3) % 1.0);
      final r = 15 * (0.5 + 1.9 * p) * k;
      paint.color = color.withValues(alpha: color.a * 0.95 * (1 - p));
      canvas.drawArc(
        Rect.fromCircle(center: _left * k, radius: r),
        math.pi - _sweep / 2,
        _sweep,
        false,
        paint,
      );
      canvas.drawArc(
        Rect.fromCircle(center: _right * k, radius: r),
        -_sweep / 2,
        _sweep,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_ArcsPainter old) => old.t != t || old.color != color;
}

/// Eleven bottom-aligned bars bouncing between 8 and 32 px, each 0.11 s
/// behind the last in a 0.7 s cycle, colours cycling through [colors].
class _EqualiserPainter extends CustomPainter {
  _EqualiserPainter({required this.t, required this.colors})
    : super(repaint: t);

  final Animation<double> t;
  final List<Color> colors;

  static const _bars = 11;
  static const _bar = 6.0;
  static const _gap = 5.0;
  static const width = _bars * _bar + (_bars - 1) * _gap;
  static const height = 32.0;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (var i = 0; i < _bars; i++) {
      final p = (t.value - i * 0.11 / 0.7) % 1.0;
      final up = p < 0.5 ? p * 2 : 2 - p * 2;
      final h = 8 + 24 * Curves.easeInOut.transform(up);
      paint.color = colors[i % colors.length];
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(i * (_bar + _gap), height - h, _bar, h),
          const Radius.circular(3),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_EqualiserPainter old) =>
      old.t != t || old.colors != colors;
}

/// 0 to 1 to 0 smoothly every [period] seconds of the timeline, from [from];
/// 0 before it.
class _Wave extends Animatable<double> {
  const _Wave({required this.from, required this.period});

  final double from;
  final double period;

  static double at(double s, double period) =>
      0.5 - 0.5 * math.cos(2 * math.pi * s / period);

  @override
  double transform(double t) {
    final s = t * _kTimeline - from;
    return s <= 0 ? 0 : at(s, period);
  }
}

/// Ten sparks from the point where the frames meet: out from 4 to 46 px as
/// [t] runs 0 to 1, shrinking, in in the first tenth and fading after.
class _SparksPainter extends CustomPainter {
  _SparksPainter({required this.t, required this.colors}) : super(repaint: t);

  final Animation<double> t;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final p = t.value;
    if (p <= 0 || p >= 1) return;
    final out = Curves.easeOut.transform(p);
    final alpha = p < 0.1 ? p / 0.1 : 1 - (p - 0.1) / 0.9;
    final paint = Paint();
    for (var i = 0; i < 10; i++) {
      final a = i * math.pi / 5;
      paint.color = colors[i % colors.length].withValues(alpha: alpha);
      canvas.drawCircle(
        Offset(math.sin(a), -math.cos(a)) * (4 + 42 * out),
        4 * (0.5 - 0.4 * out),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_SparksPainter old) => old.t != t || old.colors != colors;
}

/// The auto-dismiss bar: a 3 px track whose fill drains from the left as [t]
/// runs 0 to 1.
class _DrainPainter extends CustomPainter {
  _DrainPainter({required this.t, required this.track, required this.fill})
    : super(repaint: t);

  final Animation<double> t;
  final Color track;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    const r = Radius.circular(2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, r),
      Paint()..color = track,
    );
    final left = size.width * t.value;
    if (left >= size.width) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTRB(left, 0, size.width, size.height),
        r,
      ),
      Paint()..color = fill,
    );
  }

  @override
  bool shouldRepaint(_DrainPainter old) =>
      old.t != t || old.track != track || old.fill != fill;
}
