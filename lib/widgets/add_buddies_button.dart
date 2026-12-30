import 'package:flutter/material.dart';

import '../home/scene_colors.dart' show nightColors;
import '../theme/app_theme.dart';
import 'app_header.dart';

/// The + in the Buddies header, with how many [requests] wait behind it.
class AddBuddiesButton extends StatelessWidget {
  const AddBuddiesButton({super.key, required this.requests, required this.onTap});

  final int requests;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final danger = nightColors.danger; // the scene's, on every skin
    return Stack(
      clipBehavior: Clip.none,
      children: [
        HeaderCircleButton(
          icon: Icons.person_add_outlined,
          tooltip: switch (requests) {
            0 => 'Add buddies & requests',
            1 => 'Add buddies, 1 request waiting',
            _ => 'Add buddies, $requests requests waiting',
          },
          onTap: onTap,
        ),
        if (requests > 0)
          Positioned(
            right: 0,
            top: 0,
            // The button says it, and a tap here is a tap on the button.
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: Container(
                  padding: const EdgeInsets.all(2),
                  constraints: const BoxConstraints(minWidth: 16, minHeight: 16),
                  decoration: BoxDecoration(
                    color: danger,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Theme.of(context).scaffoldBackgroundColor, width: 1.5),
                  ),
                  child: Center(
                    child: Text('$requests',
                        style: TextStyle(
                            color: AppColors.of(context).readableForeground(danger),
                            fontSize: 9,
                            fontWeight: FontWeight.w800)),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
