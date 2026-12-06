import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// The five status toasts. The fill is a theme token, the text and icon are
/// whichever of white or dark ink reads better on it (`readableForeground`).
enum StatusKind { warn, info, success, danger, neutral }

Color statusToastFill(AppColors c, StatusKind kind) => switch (kind) {
      StatusKind.warn => c.warn,
      StatusKind.info => c.toastInfo,
      StatusKind.success => c.success,
      StatusKind.danger => c.danger,
      StatusKind.neutral => c.inkMuted,
    };

/// One floating status toast. [icon] is an optional leading icon; [busy] puts a
/// small spinner there instead. Nothing is added that the caller did not ask for.
ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showStatusToast(
  BuildContext context,
  StatusKind kind,
  String message, {
  IconData? icon,
  bool busy = false,
  Duration duration = const Duration(milliseconds: 4000),
  SnackBarAction? action,
}) {
  final colors = AppColors.of(context);
  final fill = statusToastFill(colors, kind);
  final fg = colors.readableForeground(fill);
  return ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Row(children: [
      if (busy)
        SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2, color: fg)),
      if (icon != null) Icon(icon, color: fg),
      if (busy || icon != null) const SizedBox(width: 12),
      Expanded(child: Text(message, style: TextStyle(color: fg))),
    ]),
    backgroundColor: fill,
    behavior: SnackBarBehavior.floating,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    duration: duration,
    action: action,
  ));
}

/// The clay toast (P2 mockups, Buddy_Profile_Sheet "proposed"): claySurface
/// fill, a thin claySurfaceLight border, cream text and a small rounded icon
/// whose colour carries the outcome. Same signature as [showStatusToast].
ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showClayToast(
  BuildContext context,
  StatusKind kind,
  String message, {
  IconData? icon,
  bool busy = false,
  Duration duration = const Duration(milliseconds: 4000),
  SnackBarAction? action,
}) {
  final c = AppColors.of(context);
  final cs = Theme.of(context).colorScheme;
  final (IconData? defIcon, Color tint) = switch (kind) {
    StatusKind.success => (Icons.check_circle_rounded, cs.primary),
    StatusKind.danger => (Icons.error_rounded, c.danger),
    StatusKind.warn => (Icons.warning_rounded, c.warn),
    StatusKind.info => (Icons.info_rounded, c.info),
    StatusKind.neutral => (null, c.subtleText),
  };
  final lead = icon ?? defIcon;
  return ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Row(children: [
      if (busy)
        SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2, color: tint)),
      if (!busy && lead != null) Icon(lead, size: 20, color: tint),
      if (busy || lead != null) const SizedBox(width: 10),
      Expanded(
          child: Text(message,
              style: TextStyle(
                  color: cs.onSurface,
                  fontSize: 14,
                  fontWeight: FontWeight.w700))),
    ]),
    backgroundColor: c.claySurface,
    behavior: SnackBarBehavior.floating,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
    shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: c.claySurfaceLight)),
    duration: duration,
    action: action,
  ));
}
