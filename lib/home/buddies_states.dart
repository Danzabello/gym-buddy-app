import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../widgets/skeleton_box.dart';
import 'scene_colors.dart';

/// The Buddies panel while it loads: the handle, the tabs and the rows of the
/// real one, each where it will be. The headline says aloud that it loads.
class BuddiesSkeleton extends StatelessWidget {
  const BuddiesSkeleton({super.key});

  static const _round = BorderRadius.all(Radius.circular(20));

  static Widget _row() => Container(
        height: 64,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: const BoxDecoration(color: MidnightColors.row, borderRadius: _round),
        child: const Row(children: [
          SkeletonBox.circle(size: 40),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonBox(width: 120, height: 14, radius: 7),
                SizedBox(height: 8),
                SkeletonBox(width: 72, height: 10, radius: 5),
              ],
            ),
          ),
          SizedBox(width: 8),
          SkeletonBox.circle(size: 44),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final blob = Color.alphaBlend(MidnightColors.line, MidnightColors.card);
    return ExcludeSemantics(
      child: Theme(
        // Only here: the avatars take these colours too.
        data: Theme.of(context).copyWith(extensions: [
          AppColors.of(context)
              .copyWith(claySurface: blob, claySurfaceLight: Color.alphaBlend(MidnightColors.line, blob)),
        ]),
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(), // it only cuts off what does not fit
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(height: 24, child: Center(child: SkeletonBox(width: 40, height: 4, radius: 2))),
            Container(
              height: 56,
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              padding: const EdgeInsets.all(4),
              alignment: Alignment.centerLeft,
              decoration: const BoxDecoration(
                color: MidnightColors.track,
                borderRadius: BorderRadius.all(Radius.circular(24)),
              ),
              child: const FractionallySizedBox(
                widthFactor: .5,
                child: SkeletonBox(width: double.infinity, height: 48, radius: 20),
              ),
            ),
            for (var i = 0; i < 6; i++) _row(),
          ]),
        ),
      ),
    );
  }
}

/// Where "Your buddies today" and the number will be, on the night scene.
class BuddiesHeadlineSkeleton extends StatelessWidget {
  const BuddiesHeadlineSkeleton({super.key});

  @override
  Widget build(BuildContext context) => Theme(
        data: Theme.of(context).copyWith(extensions: [nightColors]),
        child: const FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.topLeft,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(height: 8),
            SkeletonBox(width: 136, height: 14, radius: 7),
            SizedBox(height: 16),
            SkeletonBox(width: 160, height: 56, radius: 16),
          ]),
        ),
      );
}

/// The panel when the first load failed and there is nothing saved to show: not
/// known who your buddies are, so not "no buddies" either. A pull down on it
/// tries again as well.
class BuddiesLoadFailed extends StatelessWidget {
  const BuddiesLoadFailed({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(32, 40, 32, 16 + MediaQuery.paddingOf(context).bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Semantics(
            header: true,
            child: const Text(
              "Couldn't load your buddies",
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 24, height: 32 / 24, fontWeight: FontWeight.bold, color: MidnightColors.text),
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Check your internet and try again.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, height: 24 / 16, color: MidnightColors.muted),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: onRetry,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
              backgroundColor: MidnightColors.text,
              foregroundColor: SceneColors.onButton,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            child: const Text('Try again', textAlign: TextAlign.center),
          ),
        ]),
      );
}
