/// What the Shop has on sale: one rare item a week and up to three avatars and
/// three rings a day, picked on the phone from the user id and the local date.
library;

import 'dart:convert';

import '../data/avatar_catalog.dart';
import '../utils/app_dates.dart';
import 'coin_service.dart';
import 'saved_copy.dart';

const kShopAvatar = 'avatar';
const kShopRing = 'ring_color';
const kRareMinCost = 350;
const kShelfSize = 3;

/// The picks on show, by item id. Kept per user, so an item bought today
/// keeps its place until the day (or, for the rare, the week) is over.
class ShopPicks {
  const ShopPicks({
    required this.day,
    required this.week,
    this.weekly,
    this.avatars = const [],
    this.rings = const [],
  });

  /// The local date, and the Monday of its week, as `YYYY-MM-DD`.
  final String day;
  final String week;
  final String? weekly;
  final List<String> avatars;
  final List<String> rings;

  Map<String, dynamic> toSaved() =>
      {'day': day, 'week': week, 'weekly': weekly, 'avatars': avatars, 'rings': rings};

  factory ShopPicks.fromSaved(Object d) {
    final m = d as Map<String, dynamic>;
    return ShopPicks(
      day: m['day'] as String,
      week: m['week'] as String,
      weekly: m['weekly'] as String?,
      avatars: List<String>.from(m['avatars'] as List),
      rings: List<String>.from(m['rings'] as List),
    );
  }

  /// Read however old: [shopPicks] keeps only what is still current, and the
  /// Shop turns its medals from the old ones to the new.
  static Future<ShopPicks?> read(String? uid) => SavedCopy.read(uid, 'shop_picks',
      maxAge: const Duration(days: 3650), parse: ShopPicks.fromSaved);

  Future<void> save(String? uid) => SavedCopy.write(uid, 'shop_picks', toSaved());
}

/// Something the Shop sells at all, whatever the level or who owns it: an
/// avatar or a ring with a price that is not earned instead (by an
/// achievement, or in the wardrobe's tree) and, for an avatar, one the app
/// can draw.
bool _sold(ShopItem i) =>
    (i.category == kShopRing ||
        (i.category == kShopAvatar &&
            avatarCatalog.any((a) => a.id == avatarIdForAsset(i.assetId)))) &&
    i.cost > 0 &&
    i.unlockAchievementId == null &&
    i.unlockPath == null;

bool _forSale(ShopItem i) => _sold(i) && !i.isOwned;

bool shopEligible(ShopItem i, int level) => _forSale(i) && level >= i.unlockLevel;

/// FNV-1a, 32 bits: the same on every phone and app version, unlike
/// `String.hashCode`.
int stableHash(String s) {
  var h = 0x811c9dc5;
  for (final b in utf8.encode(s)) {
    h = ((h ^ b) * 0x01000193) & 0xffffffff;
  }
  return h;
}

/// [items] in this [seed]'s order. Ranking each item by its own hash means one
/// that leaves the list does not move the others.
List<ShopItem> _ranked(Iterable<ShopItem> items, String seed) {
  int rank(ShopItem i) => stableHash('$seed|${i.id}');
  return items.toList()
    ..sort((a, b) {
      final c = rank(a).compareTo(rank(b));
      return c != 0 ? c : a.id.compareTo(b.id);
    });
}

/// The picks for [now]. What [saved] holds for today and this week stays, with
/// free places filled from what is eligible, so a purchase reshuffles nothing.
ShopPicks shopPicks({
  required List<ShopItem> items,
  required int level,
  required String uid,
  required DateTime now,
  ShopPicks? saved,
}) {
  final day = localDateString(now);
  final week = localDateString(DateTime(now.year, now.month, now.day - (now.weekday - 1)));
  final ids = {for (final i in items) if (_sold(i)) i.id};
  List<String> kept(List<String>? s) =>
      saved?.day == day ? [for (final id in s!) if (ids.contains(id)) id] : [];

  final keptAvatars = kept(saved?.avatars), keptRings = kept(saved?.rings);
  final eligible = [for (final i in items) if (shopEligible(i, level)) i];

  var weekly = saved?.week == week && ids.contains(saved?.weekly) ? saved!.weekly : null;
  if (weekly == null) {
    final onShelf = {...keptAvatars, ...keptRings};
    final rare = eligible.where((i) => i.cost >= kRareMinCost && !onShelf.contains(i.id));
    weekly = _ranked(rare, '$uid|$week|rare').firstOrNull?.id;
  }

  List<String> shelf(String category, List<String> kept) => [
        ...kept,
        ..._ranked(
          eligible.where(
              (i) => i.category == category && i.id != weekly && !kept.contains(i.id)),
          '$uid|$day|$category',
        ).map((i) => i.id),
      ].take(kShelfSize).toList();

  return ShopPicks(
    day: day,
    week: week,
    weekly: weekly,
    avatars: shelf(kShopAvatar, keptAvatars),
    rings: shelf(kShopRing, keptRings),
  );
}

/// What an empty shelf says.
String emptyShelfText(List<ShopItem> items, String category, int level) {
  final left = items.where((i) => i.category == category && _forSale(i));
  final locked = [for (final i in left) if (i.unlockLevel > level) i.unlockLevel]..sort();
  if (locked.isNotEmpty) return 'More at level ${locked.first}';
  return left.isEmpty ? 'You have them all' : 'See this week\'s rare';
}

DateTime nextLocalMidnight(DateTime now) => DateTime(now.year, now.month, now.day + 1);

/// 'New picks in 5 h 12 m', rounded up so it never says 0 h 0 m.
String newPicksText(DateTime now) {
  final s = nextLocalMidnight(now).difference(now).inSeconds;
  final m = (s / 60).ceil();
  return 'New picks in ${m ~/ 60} h ${m % 60} m';
}

/// Days until the rare changes (Monday), today included.
String rareDaysLeft(DateTime now) => switch (8 - now.weekday) {
      1 => 'Last day',
      final d => '$d days left',
    };
