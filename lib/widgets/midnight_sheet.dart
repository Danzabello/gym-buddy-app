import 'package:flutter/material.dart';

import '../home/scene_colors.dart';
import '../theme/app_theme.dart';

/// A bottom sheet on midnight, on every skin (dev/buddies_mountain_spec.md):
/// the handle, then [child], which scrolls when it does not fit.
Future<T?> showMidnightSheet<T>(BuildContext context, Widget child) {
  final theme = midnightTheme(context);
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: MidnightColors.panel,
    barrierColor: MidnightColors.scrim,
    clipBehavior: Clip.antiAlias,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    sheetAnimationStyle: MediaQuery.disableAnimationsOf(context) ? AnimationStyle.noAnimation : null,
    builder: (context) => Theme(
      data: theme,
      child: SingleChildScrollView(
        padding: EdgeInsets.only(top: 12, bottom: 16 + MediaQuery.paddingOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(color: MidnightColors.muted, borderRadius: BorderRadius.circular(2)),
          ),
          child,
        ]),
      ),
    ),
  );
}

/// One row of such a sheet: at least 56 high, spoken as one item.
class MidnightRow extends StatelessWidget {
  const MidnightRow({
    super.key,
    this.icon,
    required this.title,
    this.line,
    this.danger = false,
    this.selected,
    this.label,
    this.onTap,
  }) : assert(icon != null || selected != null);

  /// Null for a radio option, which has its button there.
  final IconData? icon;
  final String title;
  final String? line;
  final bool danger;

  /// Set: a radio option, on or off.
  final bool? selected;

  /// Spoken instead of the title and the line.
  final String? label;

  /// Null and not a radio option: plain text, not a button.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final red = danger ? AppColors.of(context).danger : null;
    final radio = selected != null;
    final on = selected ?? false;
    return Semantics(
      container: true,
      excludeSemantics: true,
      button: !radio && onTap != null,
      inMutuallyExclusiveGroup: radio ? true : null,
      checked: selected,
      label: label ?? (line == null ? title : '$title. $line.'),
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Row(children: [
            Icon(
              icon ?? (on ? Icons.radio_button_checked : Icons.radio_button_unchecked),
              size: 24,
              color: red ?? (on ? MidnightColors.text : MidnightColors.muted),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: radio ? FontWeight.w500 : FontWeight.w700,
                      color: red ?? MidnightColors.text,
                    ),
                  ),
                  if (line != null) Text(line!, style: const TextStyle(fontSize: 12, color: MidnightColors.muted)),
                ],
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
