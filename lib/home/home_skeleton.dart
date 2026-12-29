import 'package:flutter/material.dart';

import '../widgets/skeleton_box.dart';
import 'buddy_wheel.dart';
import 'check_in_button.dart';
import 'glass_card.dart';
import 'scene_colors.dart';
import 'streak_number.dart';
import 'week_calendar.dart';
import 'workout_box.dart';

/// [ringLayout] on Home, with [height] between the header and the nav bar.
({double size, double above, double below}) homeRing(double width, double height) => ringLayout(
      width,
      height -
          StreakNumber.height -
          WeekCalendar.height -
          16 -
          WorkoutBox.height -
          16 -
          CheckInButton.height -
          7,
    );

/// Home while it loads, under the real header: every part's shape, where the
/// part will be.
class HomeSkeleton extends StatelessWidget {
  const HomeSkeleton({super.key, required this.height});

  /// The room between the header and the nav bar.
  final double height;

  static Widget _glass(double height, BorderRadius radius) =>
      GlassCard(radius: radius, child: SizedBox(height: height, width: double.infinity));

  @override
  Widget build(BuildContext context) {
    final ring = homeRing(MediaQuery.sizeOf(context).width, height);
    const round = BorderRadius.all(Radius.circular(24));
    final atTheSide = BuddyWheel.over + (ring.size - BuddyWheel.side) / 2;
    return Semantics(
      container: true,
      label: 'Loading your streaks',
      child: Theme(
        // On the night scene, on every skin.
        data: Theme.of(context).copyWith(extensions: [nightColors]),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: StreakNumber.height,
              margin: const EdgeInsets.symmetric(horizontal: 24),
              alignment: Alignment.centerLeft,
              child: const SkeletonBox(width: 160, height: 56, radius: 16),
            ),
            SizedBox(height: ring.above - BuddyWheel.over),
            SizedBox(
              height: BuddyWheel.over + ring.size + BuddyWheel.under,
              child: Stack(
                alignment: Alignment.topCenter,
                children: [
                  Positioned(
                      top: BuddyWheel.over, child: SkeletonBox.circle(size: ring.size)),
                  Positioned(
                      top: atTheSide,
                      left: 12,
                      child: const SkeletonBox.circle(size: BuddyWheel.side)),
                  Positioned(
                      top: atTheSide,
                      right: 12,
                      child: const SkeletonBox.circle(size: BuddyWheel.side)),
                  Positioned(
                    bottom: 0,
                    child: Container(
                      width: 128,
                      height: 36,
                      decoration: BoxDecoration(
                        color: SceneColors.nameplate,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: SceneColors.faintLine),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(height: ring.below - BuddyWheel.under),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 7),
              child: Column(
                children: [
                  _glass(WeekCalendar.height, round),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(child: _glass(WorkoutBox.height, WorkoutBox.radius)),
                      const SizedBox(width: 16),
                      Expanded(child: _glass(WorkoutBox.height, WorkoutBox.radius)),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _glass(CheckInButton.height, round),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Home when its load failed and there is nothing saved to show. Every account
/// has Coach Max's streak, so no streaks at all always means this.
class HomeLoadFailed extends StatelessWidget {
  const HomeLoadFailed({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => GlassCard(
        margin: const EdgeInsets.all(24),
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: const Text(
                "Couldn't load your streaks",
                style: TextStyle(
                  color: SceneColors.cream,
                  fontSize: 24,
                  height: 32 / 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Check your internet and try again.',
              style: TextStyle(color: SceneColors.softText, fontSize: 16, height: 24 / 16),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: onRetry,
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(56),
                backgroundColor: SceneColors.cream,
                foregroundColor: SceneColors.onButton,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              child: const Text('Try again', textAlign: TextAlign.center),
            ),
          ],
        ),
      );
}
