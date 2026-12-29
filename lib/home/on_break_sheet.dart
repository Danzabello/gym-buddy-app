import 'package:flutter/material.dart';

import 'break_sheet.dart';
import 'home_sheet.dart';
import 'scene_colors.dart';

/// On a break day: train after all? True for "Check In". It only asks; the
/// break ends on the server, when the check-in is credited.
Future<bool> showOnBreakSheet(BuildContext context) async =>
    await showHomeSheet<bool>(context, (_) => const OnBreakSheet()) == true;

class OnBreakSheet extends StatelessWidget {
  const OnBreakSheet({super.key});

  @override
  Widget build(BuildContext context) => ShieldSheet(
        title: 'On a break today',
        line: 'Your streak is safe',
        text: 'Feel like training after all? Check in and you get the break day back.',
        button: FilledButton(
          onPressed: () => Navigator.pop(context, true),
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            backgroundColor: Colors.transparent,
            foregroundColor: SceneColors.onButton,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            backgroundBuilder: (_, _, child) => DecoratedBox(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: SceneColors.checkIn,
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              child: child,
            ),
          ),
          child: const Text('Check In', textAlign: TextAlign.center),
        ),
        no: 'Stay on break',
      );
}
