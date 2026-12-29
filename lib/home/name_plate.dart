import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../widgets/ai_disclosure_tag.dart';
import 'home_symbols.dart';
import 'scene_colors.dart';

/// "3 h left", and minutes in the last hour. [spoken] is the long form.
String timeLeftText(Duration left, {bool spoken = false}) {
  final inHours = left.inMinutes >= 60;
  final n = inHours ? left.inHours : math.max(1, left.inMinutes);
  if (!spoken) return '$n ${inHours ? 'h' : 'min'} left';
  return '$n ${inHours ? 'hour' : 'minute'}${n == 1 ? '' : 's'} left to check in';
}

/// The pill over the bottom edge of the ring: who this is, whether they are
/// in, and how long is left today.
class NamePlate extends StatelessWidget {
  const NamePlate({
    super.key,
    required this.name,
    this.isCoachMax = false,
    this.checkedIn = false,
    this.onBreak = false,
    this.timeLeft,
  });

  final String name;
  final bool isCoachMax;
  final bool checkedIn;
  final bool onBreak;
  final Duration? timeLeft;

  static const _text =
      TextStyle(color: SceneColors.cream, fontSize: 16, fontWeight: FontWeight.bold);

  @override
  Widget build(BuildContext context) {
    final left = timeLeft;
    // Large text gets a wider plate, up to the side margins.
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: [
        name,
        if (isCoachMax) 'AI coach',
        if (onBreak) 'on a break today' else if (checkedIn) 'checked in today',
        if (left != null) timeLeftText(left, spoken: true),
      ].join(', '),
      child: Container(
        constraints: BoxConstraints(
          minHeight: 36,
          maxWidth: math.min(280 * math.max(1, scale), MediaQuery.sizeOf(context).width - 48),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: SceneColors.nameplate,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: SceneColors.faintLine),
          boxShadow: const [
            BoxShadow(color: SceneColors.glassShadow, offset: Offset(0, 8), blurRadius: 16),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: _text),
            ),
            if (isCoachMax) ...[const SizedBox(width: 8), const AiInlinePill()],
            if (left != null)
              // The time is never cut: very large text makes it smaller.
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 160),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(' · ${timeLeftText(left)}', style: _text),
                ),
              ),
            if (onBreak || checkedIn) ...[
              const SizedBox(width: 8),
              if (onBreak)
                const HomeSymbolIcon.shield(width: 22)
              else
                const Icon(Icons.check_rounded, size: 20, color: SceneColors.cream),
            ],
          ],
        ),
      ),
    );
  }
}
