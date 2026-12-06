import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// The quiet full-width Close button shared by All Streaks and the profile
/// dialog: clay fill, hairline border, plain label.
class QuietCloseButton extends StatelessWidget {
  const QuietCloseButton({super.key, this.onTap, this.verticalPadding = 13});

  /// Defaults to popping the current route.
  final VoidCallback? onTap;
  final double verticalPadding;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return GestureDetector(
      onTap: onTap ?? () => Navigator.pop(context),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.symmetric(vertical: verticalPadding),
        decoration: BoxDecoration(
          color: c.claySurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: c.claySurfaceLight),
        ),
        child: Center(
          child: Text('Close',
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: Theme.of(context).colorScheme.onSurface)),
        ),
      ),
    );
  }
}
