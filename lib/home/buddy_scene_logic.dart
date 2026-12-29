/// Which scene a buddy count gets. Coach Max is not a buddy and is not counted.
enum BuddyStage {
  none, few, camp, village, stars, milkyWay;

  static BuddyStage of(int buddies) => switch (buddies) {
        0 => none,
        <= 5 => few,
        <= 15 => camp,
        <= 50 => village,
        <= 1000 => stars,
        _ => milkyWay,
      };
}

/// What the ordering needs to know about one buddy.
typedef BuddyFacts = ({
  String id,
  String name,
  bool starred,
  bool unread,
  DateTime? lastMessage, // messages live 24 h, so often null
  DateTime? lastTogether, // the shared streak's last activity
  int streak,
});

int _newestFirst(DateTime? a, DateTime? b) {
  if (a == null || b == null) return a == null ? (b == null ? 0 : 1) : -1;
  return b.compareTo(a);
}

int _byName(BuddyFacts a, BuddyFacts b) => a.name.toLowerCase().compareTo(b.name.toLowerCase());

int _first(List<int Function()> rules) {
  for (final rule in rules) {
    final c = rule();
    if (c != 0) return c;
  }
  return 0;
}

/// The chat list: the 15 most recent, unread first. Search covers everyone.
List<BuddyFacts> recentBuddies(List<BuddyFacts> all, {int limit = 15}) =>
    ([...all]..sort((a, b) => _first([
              () => (b.unread ? 1 : 0) - (a.unread ? 1 : 0),
              () => _newestFirst(a.lastMessage, b.lastMessage),
              () => _newestFirst(a.lastTogether, b.lastTogether),
              () => _byName(a, b),
            ])))
        .take(limit)
        .toList();

/// The five who get a name on the mountain: starred, then who you chatted with,
/// then the longest streak.
List<BuddyFacts> namedBuddies(List<BuddyFacts> all, {int limit = 5}) =>
    ([...all]..sort((a, b) => _first([
              () => (b.starred ? 1 : 0) - (a.starred ? 1 : 0),
              () => _newestFirst(a.lastMessage, b.lastMessage),
              () => b.streak.compareTo(a.streak),
              () => _byName(a, b),
            ])))
        .take(limit)
        .toList();
