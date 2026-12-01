import 'dart:async';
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
  if (m >= 45) return (label: 'Awesome Work', icon: Icons.local_fire_department);
  if (m >= 30) return (label: 'Great Job', icon: Icons.star);
  return (label: 'Nice Work', icon: Icons.thumb_up);
}

/// A celebration overlay shown when completing a workout
/// Usage: WorkoutCelebration.show(context, workoutType: 'Cardio', duration: 45, buddyName: 'John');
class WorkoutCelebration {
  static OverlayEntry? _overlayEntry;
  static bool _isShowing = false;
  static Completer<void>? _done;

  static bool get isShowing => _isShowing;

  /// Show the celebration overlay. The future completes when it is dismissed
  /// (tap or the 4 s auto-dismiss).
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

    _overlayEntry = OverlayEntry(
      builder: (context) => _CelebrationOverlay(
        workoutType: workoutType,
        duration: duration,
        buddyName: buddyName,
        onDismiss: hide,
      ),
    );

    Overlay.of(context).insert(_overlayEntry!);

    // Auto-dismiss after 4 seconds
    Future.delayed(const Duration(seconds: 4), () {
      hide();
    });
    return _done!.future;
  }

  /// Hide the celebration overlay
  static void hide() {
    if (!_isShowing) return;
    _isShowing = false;
    _overlayEntry?.remove();
    _overlayEntry = null;
    _done?.complete();
  }
}

class _CelebrationOverlay extends StatefulWidget {
  final String workoutType;
  final int? duration;

  /// Null: a solo workout, no buddy line. Blank: a buddy with no name.
  final String? buddyName;
  final VoidCallback onDismiss;

  const _CelebrationOverlay({
    required this.workoutType,
    this.duration,
    this.buddyName,
    required this.onDismiss,
  });

  @override
  State<_CelebrationOverlay> createState() => _CelebrationOverlayState();
}

class _CelebrationOverlayState extends State<_CelebrationOverlay>
    with SingleTickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<double> _scaleAnimation;
  late Animation<double> _fadeAnimation;

  // Confetti controllers - created fresh each time
  late ConfettiController _confettiLeft;
  late ConfettiController _confettiRight;
  late ConfettiController _confettiTop;

  /// Coach Max's centre in the card, for the ripples: padding 26 + half of 130.
  final _rippleCenter = ValueNotifier<Offset?>(null);
  final _glint = ValueNotifier<Color?>(null);

  bool _disposed = false;

  @override
  void initState() {
    super.initState();

    // Animation controller
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 600),
      vsync: this,
    );

    _scaleAnimation = CurvedAnimation(
      parent: _animationController,
      curve: Curves.elasticOut,
    );

    _fadeAnimation = CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeIn,
    );

    // Create confetti controllers
    _confettiLeft = ConfettiController(duration: const Duration(seconds: 3));
    _confettiRight = ConfettiController(duration: const Duration(seconds: 3));
    _confettiTop = ConfettiController(duration: const Duration(seconds: 3));

    // Start animations
    _animationController.forward();

    // Delay confetti slightly for better effect
    Future.delayed(const Duration(milliseconds: 200), () {
      if (!_disposed && mounted) {
        _confettiLeft.play();
        _confettiRight.play();
        _confettiTop.play();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _glint.value = AppColors.of(context).success.withValues(alpha: 0.14);
  }

  @override
  void dispose() {
    _disposed = true;
    _animationController.dispose();
    // Dispose confetti controllers properly
    _confettiLeft.dispose();
    _confettiRight.dispose();
    _confettiTop.dispose();
    _rippleCenter.dispose();
    _glint.dispose();
    super.dispose();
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
  }) =>
      Align(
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
    return Material(
      type: MaterialType.transparency,
      child: GestureDetector(
        onTap: widget.onDismiss,
        child: Stack(
          children: [
            Positioned.fill(
              child: ColoredBox(
                color: Theme.of(context).colorScheme.scrim.withAlpha(0x8A), // black54
              ),
            ),
            _confetti(_confettiLeft, Alignment.topLeft, -0.5, confettiMain),
            _confetti(_confettiRight, Alignment.topRight, 3.6, confettiRight),
            _confetti(_confettiTop, Alignment.topCenter, 1.5708, confettiTop,
                particles: 30, maxForce: 15, minForce: 5, gravity: 0.3),
            Center(
              child: FadeTransition(
                opacity: _fadeAnimation,
                child: ScaleTransition(
                  scale: _scaleAnimation,
                  child: _card(c),
                ),
              ),
            ),
          ],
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
        const AnimatedCoachMax(size: 130, mood: CoachMaxMood.happy),
        const SizedBox(height: 14),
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
        const SizedBox(height: 4),
        Text(
          'Workout completed',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: c.subtleText,
          ),
        ),
        const SizedBox(height: 14),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            _chip(c, onSurface, workoutTypeIcon(widget.workoutType), widget.workoutType),
            if (widget.duration != null)
              _chip(c, onSurface, Icons.timer, '${widget.duration} min'),
          ],
        ),
        if (buddy != null) ...[
          const SizedBox(height: 12),
          _buddyLine(c, onSurface, buddy.isEmpty ? 'your buddy' : buddy),
        ],
        const SizedBox(height: 18),
        _ContinueButton(onPressed: widget.onDismiss),
        const SizedBox(height: 12),
        // Last in the card, so screen readers reach it last.
        _aiNote(c),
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
          Container(
            height: 1,
            width: double.infinity,
            color: c.claySurfaceLight,
          ),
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

/// The orange Continue button.
class _ContinueButton extends StatelessWidget {
  const _ContinueButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final fill = c.streakOrange;
    final radius = BorderRadius.circular(16);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(color: c.shadowSoft30, blurRadius: 12, offset: const Offset(0, 4)),
        ],
      ),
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
    );
  }
}
