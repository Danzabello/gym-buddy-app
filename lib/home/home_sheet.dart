import 'package:flutter/material.dart';

import 'scene_colors.dart';

/// Home's bottom sheet: night green, radius 32, closed by the back button, a
/// swipe down or a tap outside. With reduced motion it is just there.
Future<T?> showHomeSheet<T>(BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      clipBehavior: Clip.antiAlias,
      backgroundColor: SceneColors.sheet,
      sheetAnimationStyle:
          MediaQuery.disableAnimationsOf(context) ? AnimationStyle.noAnimation : null,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
        side: BorderSide(color: SceneColors.sheetEdge),
      ),
      // It is night here on every skin.
      builder: (context) => Theme(
        data: Theme.of(context).copyWith(extensions: [nightColors]),
        child: Builder(builder: builder),
      ),
    );

/// The title of a sheet with its buttons, 48 each.
class SheetTitle extends StatelessWidget {
  const SheetTitle(this.title, {super.key, required this.actions});

  final String title;
  final List<({IconData icon, String label, VoidCallback onTap})> actions;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: const TextStyle(
                  color: SceneColors.cream,
                  fontSize: 24,
                  height: 32 / 24,
                  letterSpacing: 0,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          for (final a in actions)
            IconButton(
              onPressed: a.onTap,
              tooltip: a.label,
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              icon: Icon(a.icon, color: SceneColors.cream, size: 24),
            ),
        ],
      );
}
