import 'package:flutter/material.dart';

import 'buddy_scene_logic.dart';
import 'scene_colors.dart';

/// The search on the Buddies panel. The page holds it, for the header's button
/// ([open]); the panel answers by opening, and clears it when it closes.
class BuddiesSearch extends ChangeNotifier {
  final text = TextEditingController();
  final focus = FocusNode();

  void open() => notifyListeners();

  void clear() {
    text.clear();
    focus.unfocus();
  }

  @override
  void dispose() {
    text.dispose();
    focus.dispose();
    super.dispose();
  }
}

String _plain(String? s) => (s ?? '').trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// Whose display name or username holds [query], in the order of Chats; null
/// when nothing is asked. Capitals and extra spaces do not count.
List<BuddyFacts>? searchBuddies(List<BuddyFacts> all, Map<String, String?> usernames, String query) {
  final q = _plain(query);
  if (q.isEmpty) return null;
  final found = [
    for (final b in all)
      if (_plain(b.name).contains(q) || _plain(usernames[b.id]).contains(q)) b,
  ];
  return recentBuddies(found, limit: found.length);
}

/// The field under the tabs: 48 high, more only for large text.
class BuddiesSearchField extends StatelessWidget {
  const BuddiesSearchField({super.key, required this.search, required this.total, required this.onChanged});

  final BuddiesSearch search;
  final int total;

  /// After every change of the text, the clear button's too.
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final label = total == 1 ? 'Search your buddy' : 'Search all $total buddies';
    const none = OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(24)),
      borderSide: BorderSide.none,
      gapPadding: 0, // it would add to the 16 at the end
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: ListenableBuilder(
        listenable: search.text,
        builder: (context, _) {
          final empty = search.text.text.isEmpty;
          return Semantics(
            // The hint is read out only while the field is empty.
            label: empty ? null : label,
            child: TextField(
              controller: search.text,
              focusNode: search.focus,
              onChanged: (_) => onChanged(),
              autocorrect: false,
              textInputAction: TextInputAction.search,
              cursorColor: MidnightColors.text,
              style: const TextStyle(fontSize: 16, height: 24 / 16, color: MidnightColors.text),
              decoration: InputDecoration(
                hintText: label,
                hintMaxLines: 1,
                hintStyle: const TextStyle(
                    fontSize: 16, height: 24 / 16, color: MidnightColors.rowMuted, overflow: TextOverflow.ellipsis),
                filled: true,
                fillColor: MidnightColors.track,
                border: none,
                enabledBorder: none,
                focusedBorder: none,
                isDense: true,
                contentPadding: const EdgeInsets.fromLTRB(0, 12, 16, 12),
                prefixIcon: const Padding(
                  // 12 to the text: Material adds 4 itself.
                  padding: EdgeInsets.only(left: 16, right: 8),
                  child: Icon(Icons.search, size: 20, color: MidnightColors.rowMuted),
                ),
                prefixIconConstraints: const BoxConstraints(minHeight: 48),
                suffixIcon: empty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close, size: 20, color: MidnightColors.rowMuted),
                        onPressed: () {
                          search.text.clear();
                          onChanged();
                        },
                      ),
                suffixIconConstraints: const BoxConstraints.tightFor(width: 48, height: 48),
              ),
            ),
          );
        },
      ),
    );
  }
}
