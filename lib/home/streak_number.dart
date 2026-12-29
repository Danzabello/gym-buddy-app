import 'package:flutter/material.dart';

import 'scene_colors.dart';

/// The big number at the top of Home, or the invitation where a buddy could
/// be ([streak] null). One fixed height, so a swipe never moves the ring; what
/// does not fit (1000 days, very large text) is drawn smaller.
class StreakNumber extends StatelessWidget {
  const StreakNumber({super.key, required this.streak});

  final int? streak;

  static const height = 72.0;

  static const _big = TextStyle(
    color: SceneColors.cream,
    shadows: SceneColors.textHalo,
    fontSize: 24,
    fontWeight: FontWeight.bold,
  );
  static const _soft = TextStyle(
    color: SceneColors.softText,
    shadows: SceneColors.textHalo,
    fontWeight: FontWeight.w500,
  );

  @override
  Widget build(BuildContext context) => Container(
        height: height,
        margin: const EdgeInsets.symmetric(horizontal: 24),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: streak == null
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Start a streak', style: _big),
                    Text('Add a buddy and climb together.',
                        style: _soft.copyWith(fontSize: 16)),
                  ],
                )
              : Text.rich(TextSpan(children: [
                  TextSpan(
                    text: '$streak',
                    style: _big.copyWith(fontSize: 80, height: 0.9, letterSpacing: -3),
                  ),
                  TextSpan(text: ' day streak', style: _soft.copyWith(fontSize: 24)),
                ])),
        ),
      );
}
