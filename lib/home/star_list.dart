import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_theme.dart';
import '../widgets/custom_streak_selector.dart';
import '../widgets/status_toast.dart';

/// A buddy in the star list, and whether I starred them.
typedef StarBuddy = ({String streakId, String name, String avatarId, int streak, bool starred});

/// All my buddies with a star beside each, in the look of the Custom picker. A
/// tap on a star saves it straight away through [onStar], which answers
/// whether it was saved.
class StarList extends StatefulWidget {
  const StarList({super.key, required this.buddies, required this.onStar});

  final List<StarBuddy> buddies;
  final Future<bool> Function(String streakId, bool on) onStar;

  @override
  State<StarList> createState() => _StarListState();
}

class _StarListState extends State<StarList> {
  late final _starred = {
    for (final b in widget.buddies)
      if (b.starred) b.streakId,
  };
  final _saving = <String>{};
  var _query = '';

  Future<void> _tap(StarBuddy buddy) async {
    // The second tap of a double tap on the climb lands here as the page comes.
    if (!ModalRoute.of(context)!.animation!.isCompleted) return;
    final id = buddy.streakId;
    if (!_saving.add(id)) return; // one save at a time for each star
    HapticFeedback.selectionClick();
    final on = !_starred.contains(id);
    void show(bool on) => setState(() => on ? _starred.add(id) : _starred.remove(id));
    show(on);
    final saved = await widget.onStar(id, on);
    _saving.remove(id);
    if (saved || !mounted) return;
    show(!on);
    showStatusToast(context, StatusKind.danger, "Couldn't save that star. Try again.");
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final shown = [
      for (final b in widget.buddies)
        if (b.name.toLowerCase().contains(_query.toLowerCase())) b,
    ];
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, size: 18),
          tooltip: 'Back to the climb',
          onPressed: () => Navigator.maybePop(context),
        ),
        title: const Text('Star your buddies',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
      ),
      body: Column(
        children: [
          BuddySearchField(onChanged: (v) => setState(() => _query = v)),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(12, 4, 12, 20 + MediaQuery.paddingOf(context).bottom),
              children: [
                BuddySectionHeader('Buddies', count: shown.length, countColor: c.warn),
                for (final b in shown) _row(b, c),
                if (shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: Text('No matches',
                        textAlign: TextAlign.center, style: TextStyle(color: c.subtleText)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(StarBuddy buddy, AppColors c) {
    final on = _starred.contains(buddy.streakId);
    return BuddyRow(
      key: ValueKey('star_${buddy.streakId}'),
      name: buddy.name,
      avatarId: buddy.avatarId,
      streak: buddy.streak,
      action: Semantics(
        container: true,
        button: true,
        label: '${on ? 'Unstar' : 'Star'} ${buddy.name}',
        onTap: () => _tap(buddy),
        excludeSemantics: true,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _tap(buddy),
          child: SizedBox.square(
            dimension: 48,
            child: Center(
              child: BuddyRowButton(
                icon: on ? Icons.star_rounded : Icons.star_outline_rounded,
                color: on ? c.warn : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
