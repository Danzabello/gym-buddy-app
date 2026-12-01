import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:confetti/confetti.dart';
import '../theme/app_theme.dart';
import '../theme/confetti_colors.dart';
import 'avatars/animated_coach_max.dart';
import 'checkin_ripples.dart';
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

/// How long the celebration stays before it dismisses itself.
const kCelebrationStay = Duration(seconds: 8);

/// The overlay's timeline in seconds. The drain bar runs to 8.3 s, so it
/// empties under the 400 ms exit that starts at [kCelebrationStay].
const double _kTimeline = 8.3;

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

  /// Show the celebration overlay. The future completes when it is dismissed
  /// (a tap, Continue or the [kCelebrationStay] auto-dismiss).
  static Future<void> show(
    BuildContext context, {
    required String workoutType,
    int? duration,
    String? buddyName,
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
  final VoidCallback onDismiss;
  final VoidCallback onDispose;

  const _CelebrationOverlay({
    super.key,
    required this.workoutType,
    this.duration,
    this.buddyName,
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
  late final _exitFade = ReverseAnimation(
    CurvedAnimation(parent: _exit, curve: Curves.easeIn),
  );
  late final _exitScale = Tween(
    begin: 1.0,
    end: 0.96,
  ).animate(CurvedAnimation(parent: _exit, curve: Curves.easeIn));

  // Confetti controllers - created fresh each time
  final _confettiLeft = ConfettiController(
    duration: const Duration(seconds: 3),
  );
  final _confettiRight = ConfettiController(
    duration: const Duration(seconds: 3),
  );
  final _confettiTop = ConfettiController(duration: const Duration(seconds: 3));
  Timer? _confettiDelay;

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
    _sway.repeat(reverse: true);
    _arcs.repeat();
    _eq.repeat();
    // Delay confetti slightly for better effect
    _confettiDelay = Timer(const Duration(milliseconds: 200), () {
      _confettiLeft.play();
      _confettiRight.play();
      _confettiTop.play();
    });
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
    _confettiDelay?.cancel();
    for (final a in [_t, _exit, _sway, _arcs, _eq]) {
      a.dispose();
    }
    // Dispose confetti controllers properly
    _confettiLeft.dispose();
    _confettiRight.dispose();
    _confettiTop.dispose();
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

  Widget _confetti(
    ConfettiController controller,
    Alignment alignment,
    double direction,
    List<Color> colors, {
    int particles = 20,
    double maxForce = 20,
    double minForce = 10,
    double gravity = 0.2,
  }) => Align(
    alignment: alignment,
    child: ConfettiWidget(
      confettiController: controller,
      blastDirection: direction,
      emissionFrequency: 0.05,
      numberOfParticles: particles,
      maxBlastForce: maxForce,
      minBlastForce: minForce,
      gravity: gravity,
      colors: colors,
    ),
  );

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
              if (!_reduce) ...[
                _confetti(_confettiLeft, Alignment.topLeft, -0.5, confettiMain),
                _confetti(
                  _confettiRight,
                  Alignment.topRight,
                  3.6,
                  confettiRight,
                ),
                _confetti(
                  _confettiTop,
                  Alignment.topCenter,
                  1.5708,
                  confettiTop,
                  particles: 30,
                  maxForce: 15,
                  minForce: 5,
                  gravity: 0.3,
                ),
              ],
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
                _rippleCenter.value = Offset(box.maxWidth / 2, 26 + 65);
                return CheckInRipples(
                  center: _rippleCenter,
                  shadow: c.shadowSoft24,
                  glint: _glint,
                  breathe: kAlwaysDismissedAnimation,
                );
              },
            ),
          ),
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
    final buddy = widget.buddyName?.trim();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _hero(c),
        const SizedBox(height: 14),
        _rise(
          _headline,
          Text.rich(
            TextSpan(
              text: tier.label,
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
            'Workout completed',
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
        if (buddy != null) ...[
          const SizedBox(height: 12),
          _rise(
            _details[2],
            _buddyLine(c, onSurface, buddy.isEmpty ? 'your buddy' : buddy),
          ),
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
        const SizedBox(height: 12),
        // Last in the card, so screen readers reach it last.
        _rise(_details[4], _aiNote(c), slide: false),
      ],
    );
  }

  /// Coach Max, 130 px, swaying with sound arcs off his ear plates, and the
  /// equaliser under him. Under reduced motion Coach Max alone, still in his
  /// happy pose (AnimatedCoachMax runs no ticker then), as on the dashboard
  /// and the check-in sheet: owner decision 2026-12-01.
  Widget _hero(AppColors c) {
    if (_reduce) {
      return const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedCoachMax(size: 130, mood: CoachMaxMood.happy),
          SizedBox(height: 6 + _EqualiserPainter.height),
        ],
      );
    }
    final accent = Theme.of(context).colorScheme.primary;
    final max = SizedBox.square(
      dimension: 130,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          const AnimatedCoachMax(
            size: 130,
            mood: CoachMaxMood.happy,
            speakerPulse: true,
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

  Widget _buddyLine(AppColors c, Color onSurface, String name) => Container(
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
            'Great workout with $name. The streak keeps growing.',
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
