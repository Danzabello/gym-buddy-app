import 'package:flutter/material.dart';

import 'scene_colors.dart';

const _up = Cubic(.22, 1, .36, 1);
const _moves = AnimationStyle(
  duration: Duration(milliseconds: 380),
  curve: _up,
  reverseDuration: Duration(milliseconds: 340),
  reverseCurve: FlippedCurve(Cubic(.4, 0, .9, .6)),
);

/// Home's bottom sheet: night green, radius 32, closed by the back button, a
/// swipe down or a tap outside. With reduced motion it is just there.
Future<T?> showHomeSheet<T>(BuildContext context, WidgetBuilder builder) {
  final navigator = Navigator.of(context);
  final words = MaterialLocalizations.of(context);
  return navigator.push(_HomeSheetRoute<T>(
    capturedThemes: InheritedTheme.capture(from: context, to: navigator.context),
    isScrollControlled: true,
    useSafeArea: true,
    barrierLabel: words.scrimLabel,
    barrierOnTapHint: words.scrimOnTapHint(words.bottomSheetLabel),
    modalBarrierColor: Theme.of(context).bottomSheetTheme.modalBarrierColor,
    sheetAnimationStyle:
        MediaQuery.disableAnimationsOf(context) ? AnimationStyle.noAnimation : _moves,
    elevation: 0,
    backgroundColor: Colors.transparent, // its own, so that it can shrink
    // Behind another sheet it shrinks; a whole page leaves it as it is.
    builder: (context) => ScaleTransition(
      alignment: Alignment.topCenter,
      scale: ModalRoute.of(context)!
          .secondaryAnimation!
          .drive(Tween(begin: 1.0, end: .95).chain(CurveTween(curve: _up))),
      child: Material(
        color: SceneColors.sheet,
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
          side: BorderSide(color: SceneColors.sheetEdge),
        ),
        // It is night here on every skin.
        child: Theme(
          data: Theme.of(context).copyWith(extensions: [nightColors]),
          child: Builder(builder: builder),
        ),
      ),
    ),
  ));
}

class _HomeSheetRoute<T> extends ModalBottomSheetRoute<T> {
  _HomeSheetRoute({
    required super.builder,
    required super.capturedThemes,
    required super.isScrollControlled,
    required super.useSafeArea,
    required super.barrierLabel,
    required super.barrierOnTapHint,
    required super.modalBarrierColor,
    required super.sheetAnimationStyle,
    required super.elevation,
    required super.backgroundColor,
  });

  /// While it moves nothing takes a tap. The second one of a double tap would
  /// close the sheet, or go through it to what lies behind: a face on the
  /// climb, Check In.
  @override
  Iterable<OverlayEntry> createOverlayEntries() => [
        ...super.createOverlayEntries(),
        OverlayEntry(
          builder: (_) => AnimatedBuilder(
            animation: animation!,
            builder: (_, _) => animation!.isAnimating
                ? const AbsorbPointer(child: SizedBox.expand())
                : const SizedBox.shrink(),
          ),
        ),
      ];
}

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
