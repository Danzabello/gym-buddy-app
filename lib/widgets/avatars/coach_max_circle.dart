import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// The circle behind Coach Max ("teal glow"): a soft info-coloured glow on the
/// clay surface. Tokens only, so it follows the accent skin. The glow is
/// semi-transparent, so [BoxDecoration.color] carries the opaque base.
BoxDecoration coachMaxCircleDecoration(BuildContext context) {
  final c = AppColors.of(context);
  return BoxDecoration(
    shape: BoxShape.circle,
    color: c.claySurface,
    gradient: RadialGradient(
      center: const Alignment(0, -0.08),
      radius: 0.736,
      colors: [
        c.info.withValues(alpha: 0.75),
        c.info.withValues(alpha: 0.35),
        c.claySurface,
      ],
      stops: const [0, 0.45, 1],
    ),
  );
}

/// The accent ring drawn over the figure (use as `foregroundDecoration`).
/// Width: 2 px from 36 up, 1.5 px from 24 to 35, 1 px under 24.
BoxDecoration coachMaxRingDecoration(BuildContext context, double size) {
  return BoxDecoration(
    shape: BoxShape.circle,
    border: Border.all(
      color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.6),
      width: coachMaxRingWidth(size),
    ),
  );
}

double coachMaxRingWidth(double size) =>
    size >= 36 ? 2 : (size >= 24 ? 1.5 : 1);
