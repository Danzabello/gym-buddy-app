import 'package:flutter/material.dart';

import 'home_symbols.dart';
import 'scene_colors.dart';

/// Asks whether to take a break today. True for yes; with none [left] it only
/// explains.
Future<bool> showBreakSheet(BuildContext context, {required int left}) async {
  final yes = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: SceneColors.sheet,
    sheetAnimationStyle:
        MediaQuery.disableAnimationsOf(context) ? AnimationStyle.noAnimation : null,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      side: BorderSide(color: SceneColors.sheetEdge),
    ),
    builder: (_) => BreakSheet(left: left),
  );
  return yes == true;
}

class BreakSheet extends StatelessWidget {
  const BreakSheet({super.key, required this.left});

  final int left;

  @override
  Widget build(BuildContext context) {
    const soft = TextStyle(color: SceneColors.softText, fontSize: 16, height: 24 / 16);
    const bold = TextStyle(fontSize: 16, fontWeight: FontWeight.bold);
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(20));
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + MediaQuery.viewPaddingOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const HomeSymbolIcon.shield(width: 72),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: const Text(
                        'Take a break day?',
                        style: TextStyle(
                          color: SceneColors.cream,
                          fontSize: 24,
                          height: 32 / 24,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Text('$left left until next week', style: soft),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            left > 0
                ? 'Taking a break counts as your workout for today without breaking your streak.'
                : 'You\'ve used all your break days this week. Check back Monday!',
            style: soft.copyWith(color: SceneColors.cream),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: left > 0 ? () => Navigator.pop(context, true) : null,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(56),
              backgroundColor: SceneColors.cream,
              foregroundColor: SceneColors.onButton,
              disabledBackgroundColor: SceneColors.faintLine,
              disabledForegroundColor: SceneColors.softText,
              shape: shape,
              textStyle: bold,
            ),
            child: const Text('Yes, take a break', textAlign: TextAlign.center),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            style: TextButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              foregroundColor: SceneColors.cream,
              shape: shape,
              textStyle: bold.copyWith(fontWeight: FontWeight.w500),
            ),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
  }
}
