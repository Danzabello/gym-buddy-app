import 'package:flutter/material.dart';

import 'home_sheet.dart';
import 'home_symbols.dart';
import 'scene_colors.dart';

/// Asks whether to take a break today. True for yes; with none [left] it only
/// explains.
Future<bool> showBreakSheet(BuildContext context, {required int left}) async {
  final yes = await showHomeSheet<bool>(context, (_) => BreakSheet(left: left));
  return yes == true;
}

class BreakSheet extends StatelessWidget {
  const BreakSheet({super.key, required this.left});

  final int left;

  @override
  Widget build(BuildContext context) {
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(20));
    return ShieldSheet(
      title: 'Take a break day?',
      line: '$left left until next week',
      text: left > 0
          ? 'Taking a break counts as your workout for today without breaking your streak. '
              'Feel like training later? Just check in and you get the break day back.'
          : 'You\'ve used all your break days this week. Check back Monday!',
      button: FilledButton(
        onPressed: left > 0 ? () => Navigator.pop(context, true) : null,
        style: FilledButton.styleFrom(
          minimumSize: const Size.fromHeight(56),
          backgroundColor: SceneColors.cream,
          foregroundColor: SceneColors.onButton,
          disabledBackgroundColor: SceneColors.faintLine,
          disabledForegroundColor: SceneColors.softText,
          shape: shape,
          textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        child: const Text('Yes, take a break', textAlign: TextAlign.center),
      ),
      no: 'Cancel',
    );
  }
}

/// A question about a break day: the shield, a title with a [line] under it,
/// the [text], a big [button], and a text button [no] that answers false.
class ShieldSheet extends StatelessWidget {
  const ShieldSheet({
    super.key,
    required this.title,
    required this.line,
    required this.text,
    required this.button,
    required this.no,
  });

  final String title, line, text, no;
  final Widget button;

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
                      child: Text(
                        title,
                        style: const TextStyle(
                          color: SceneColors.cream,
                          fontSize: 24,
                          height: 32 / 24,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Text(line, style: soft),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(text, style: soft.copyWith(color: SceneColors.cream)),
          const SizedBox(height: 24),
          button,
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            style: TextButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              foregroundColor: SceneColors.cream,
              shape: shape,
              textStyle: bold.copyWith(fontWeight: FontWeight.w500),
            ),
            child: Text(no, textAlign: TextAlign.center),
          ),
        ],
      ),
    );
  }
}
