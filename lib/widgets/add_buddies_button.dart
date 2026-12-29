import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../theme/accent_theme_provider.dart';
import '../theme/app_theme.dart';
import 'app_header.dart';

/// The + in the Buddies header, with how many [requests] wait behind it.
class AddBuddiesButton extends StatelessWidget {
  const AddBuddiesButton({super.key, required this.requests, required this.onTap});

  final int requests;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final danger = context.watch<AccentThemeProvider>().palette.statusDanger;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        HeaderCircleButton(
          icon: Icons.person_add_outlined,
          tooltip: 'Add buddies & requests',
          onTap: onTap,
        ),
        if (requests > 0)
          Positioned(
            right: 0,
            top: 0,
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
      ],
    );
  }
}
