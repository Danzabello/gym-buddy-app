import 'package:flutter/material.dart';

import '../widgets/press_scale.dart';
import 'glass_card.dart';
import 'scene_colors.dart';

/// Home's one big button: "Check In", "Checked In" or "On a break". On a break
/// it still starts a check-in, which ends the break.
class CheckInButton extends StatelessWidget {
  const CheckInButton({
    super.key,
    required this.done,
    required this.onBreak,
    required this.busy,
    required this.onTap,
  });

  final bool done;
  final bool onBreak;

  /// A check-in is opening: a spinner, and taps do nothing.
  final bool busy;
  final VoidCallback onTap;

  static const height = 64.0;

  @override
  Widget build(BuildContext context) {
    final glass = onBreak && !done;
    final ink = glass ? SceneColors.cream : SceneColors.onButton;
    final tap = done || busy ? null : onTap;
    final content = SizedBox(
      height: height,
      child: Center(
        child: busy
            ? SizedBox.square(
                dimension: 24,
                child: CircularProgressIndicator(strokeWidth: 3, color: ink),
              )
            : Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(children: [
                    if (done) ...[
                      Icon(Icons.check_rounded, size: 28, color: ink),
                      const SizedBox(width: 8),
                    ],
                    Text(
                      done ? 'Checked In' : (glass ? 'On a break' : 'Check In'),
                      style: TextStyle(color: ink, fontSize: 24, fontWeight: FontWeight.bold),
                    ),
                  ]),
                ),
              ),
      ),
    );
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: !done,
      enabled: tap != null,
      onTap: tap,
      label: done
          ? 'Checked in today'
          : busy
              ? 'Opening your check-in'
              : glass
                  ? 'On a break today. Tap to check in anyway'
                  : 'Check In',
      child: PressScale(
        onTap: tap,
        child: glass
            ? GlassCard(child: content)
            : DecoratedBox(
                decoration: BoxDecoration(
                  color: done ? SceneColors.checkedIn : null,
                  gradient: done
                      ? null
                      : const LinearGradient(
                          colors: SceneColors.checkIn,
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                  borderRadius: BorderRadius.circular(24),
                ),
                child: content,
              ),
      ),
    );
  }
}
