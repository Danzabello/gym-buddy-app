import 'package:flutter/material.dart';

import '../home/scene_colors.dart';
import '../theme/app_theme.dart';

/// The look of a text button on the midnight screens of Buddies: 48 high,
/// a pill, and never smaller than its words.
ButtonStyle midnightButton({Color? fill, required Color ink, Size minimumSize = const Size(96, 48)}) =>
    FilledButton.styleFrom(
      minimumSize: minimumSize,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      backgroundColor: fill ?? Colors.transparent,
      foregroundColor: ink,
      disabledBackgroundColor: fill,
      disabledForegroundColor: ink,
      side: fill == null ? BorderSide(color: ink) : null,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
    );

/// Asks before something that cannot be undone, on midnight: Cancel, and
/// [confirm] in red. False when it is dismissed.
Future<bool> confirmOnMidnight(
  BuildContext context, {
  IconData? icon,
  required String title,
  required String question,
  Widget? details,
  required String confirm,
}) async {
  final theme = midnightTheme(context);
  final yes = await showDialog<bool>(
    context: context,
    builder: (_) => Theme(
      data: theme,
      child: Builder(builder: (context) {
        final c = AppColors.of(context);
        // One line each beside the other, smaller when the text is very large.
        Widget button(String text, {Color? fill, required Color ink, required bool answer}) => Expanded(
              child: FilledButton(
                style: midnightButton(fill: fill, ink: ink),
                onPressed: () => Navigator.pop(context, answer),
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(text)),
              ),
            );
        return AlertDialog(
          scrollable: true,
          backgroundColor: MidnightColors.card,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Column(children: [
            if (icon != null) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: c.warn.withValues(alpha: .12), shape: BoxShape.circle),
                child: Icon(icon, color: c.warn, size: 28),
              ),
              const SizedBox(height: 12),
            ],
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: MidnightColors.text),
            ),
          ]),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(
              question,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 14, color: MidnightColors.muted),
            ),
            if (details != null) ...[const SizedBox(height: 16), details],
          ]),
          actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          actions: [
            Row(children: [
              button('Cancel', ink: MidnightColors.text, answer: false),
              const SizedBox(width: 12),
              button(confirm, fill: c.danger, ink: c.readableForeground(c.danger), answer: true),
            ]),
          ],
        );
      }),
    ),
  );
  return yes ?? false;
}
