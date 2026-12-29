import 'package:flutter/material.dart';

import 'climb_button.dart';
import 'home_sheet.dart';
import 'scene_colors.dart';

/// One way to choose who climbs, and who that gives.
typedef ClimbChoice = ({
  String title,
  String subtitle,
  bool selected,
  List<({String name, ClimbFace face})> buddies,
});

/// Asks who climbs with me. The place of the choice in [choices], or null.
Future<int?> showClimbFilter(BuildContext context, List<ClimbChoice> choices) =>
    showHomeSheet<int>(context, (_) => ClimbFilterSheet(choices: choices));

class ClimbFilterSheet extends StatelessWidget {
  const ClimbFilterSheet({super.key, required this.choices});

  final List<ClimbChoice> choices;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(24, 16, 24, 32 + MediaQuery.viewPaddingOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SheetTitle('Who climbs with you?', actions: [
              (icon: Icons.close_rounded, label: 'Close', onTap: () => Navigator.maybePop(context)),
            ]),
            const Text(
              '4 buddies at a time. Coach Max always comes along.',
              style: TextStyle(color: SceneColors.softText, fontSize: 16, height: 24 / 16),
            ),
            const SizedBox(height: 16),
            for (final (i, choice) in choices.indexed) ...[
              if (i > 0) const SizedBox(height: 8),
              _row(context, i, choice),
            ],
          ],
        ),
      );

  Widget _row(BuildContext context, int i, ClimbChoice choice) {
    void pick() {
      // A second tap while the sheet slides away must not close Home's climb.
      if (ModalRoute.of(context)?.isCurrent ?? true) Navigator.pop(context, i);
    }

    final names = [for (final b in choice.buddies) b.name].join(', ');
    return Semantics(
      container: true,
      button: true,
      selected: choice.selected,
      label: '${choice.title}. ${choice.subtitle}.${names.isEmpty ? '' : ' $names'}',
      onTap: pick,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: pick,
        child: Container(
          constraints: const BoxConstraints(minHeight: 72),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: SceneColors.choice,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
                color: choice.selected ? SceneColors.cream : Colors.transparent, width: 2),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(choice.title,
                        style: const TextStyle(
                            color: SceneColors.cream, fontSize: 16, fontWeight: FontWeight.bold)),
                    Text(choice.subtitle,
                        style: const TextStyle(
                            color: SceneColors.softText, fontSize: 12, height: 16 / 12)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              FaceStack([for (final b in choice.buddies) b.face], overlap: 8),
            ],
          ),
        ),
      ),
    );
  }
}
