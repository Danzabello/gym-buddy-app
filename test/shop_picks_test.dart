import 'package:flutter_test/flutter_test.dart';
import 'package:gym_buddy_app/services/coin_service.dart';
import 'package:gym_buddy_app/services/shop_picks.dart';

import 'support/shop_items.dart';

void main() {
  const me = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
  final wed = DateTime(2026, 12, 23, 10); // a Wednesday
  ShopPicks pick(DateTime now,
          {List<ShopItem>? items, int level = 20, ShopPicks? saved, String uid = me}) =>
      shopPicks(items: items ?? shopCatalogue(), level: level, uid: uid, now: now, saved: saved);
  List<String> shelves(ShopPicks p) => [...p.avatars, ...p.rings];

  test('the hash is the published FNV-1a, so it never changes between versions', () {
    expect(stableHash(''), 0x811c9dc5);
    expect(stableHash('a'), 0xe40c292c);
    expect(stableHash('foobar'), 0xbf9cf968);
  });

  test('the same day gives the same picks, whatever the hour or the list order', () {
    final a = pick(DateTime(2026, 12, 23, 0, 0, 1));
    final b = pick(DateTime(2026, 12, 23, 23, 59), items: shopCatalogue().reversed.toList());
    expect(b.toSaved(), a.toSaved());
    expect(a.avatars, hasLength(3));
    expect(a.rings, hasLength(3));
    expect(a.weekly, isNotNull);
  });

  test('the shelves change from day to day, the rare only on Monday', () {
    final week = [for (var d = 21; d <= 27; d++) pick(DateTime(2026, 12, d, 9))];
    expect({for (final p in week) p.weekly}, hasLength(1));
    expect({for (final p in week) p.week}, {'2026-12-21'});
    expect({for (final p in week) shelves(p).join()}.length, greaterThan(3));
    expect(pick(DateTime(2026, 12, 28)).week, '2026-12-28');
    final rares = {for (var w = 0; w < 12; w++) pick(DateTime(2026, 12, 21 + 7 * w)).weekly};
    expect(rares.length, greaterThan(2));
  });

  test('two people do not all get the same shelves', () {
    expect({for (var i = 0; i < 8; i++) shelves(pick(wed, uid: 'user-$i')).join()}.length,
        greaterThan(3));
  });

  test('the rare costs at least 350 and is never on a shelf, over a year', () {
    final cost = {for (final i in shopCatalogue()) i.id: i.cost};
    ShopPicks? saved;
    for (var d = 0; d < 365; d++) {
      final p = pick(DateTime(2026, 12, 21 + d), saved: saved);
      expect(cost[p.weekly]! >= kRareMinCost, isTrue);
      expect(shelves(p), isNot(contains(p.weekly)));
      saved = p;
    }
  });

  test('locked, owned, earned, free, hidden-in-the-tree and undrawable items are left out', () {
    final all = <String>{};
    for (var d = 0; d < 60; d++) {
      final p = pick(DateTime(2026, 12, 21 + d), level: 5);
      all.addAll([...shelves(p), if (p.weekly != null) p.weekly!]);
    }
    expect(all, isNotEmpty);
    expect(all, isNot(contains('dragon')), reason: 'level 7');
    expect(all, isNot(contains('sunflower')), reason: 'level 6');
    expect(all, isNot(contains('owned_ring')));
    expect(all, isNot(contains('eagle')), reason: 'an achievement');
    expect(all, isNot(contains('crown')), reason: 'free, an achievement');
    expect(all, isNot(contains('shark')), reason: 'free in the wardrobe at its level');
    expect(all, isNot(contains('mystery')), reason: 'the app would draw a lion');
    expect(all, isNot(contains('frame')));
    expect(all, isNot(contains('badge')));
    expect(all, isNot(contains('streak')));
  });

  test('a bought item keeps its place until tomorrow, and the rare until Monday', () {
    final before = pick(wed);
    final bought = {before.rings[1], before.weekly!};
    final items = shopCatalogue(owned: bought);
    final after = pick(wed.add(const Duration(hours: 3)), items: items, saved: before);
    expect(after.toSaved(), before.toSaved());

    final tomorrow = pick(DateTime(2026, 12, 24), items: items, saved: after);
    expect(shelves(tomorrow), isNot(contains(before.rings[1])));
    expect(tomorrow.weekly, before.weekly);
    expect(pick(DateTime(2026, 12, 28), items: items, saved: tomorrow).weekly,
        isNot(before.weekly));
  });

  test('levelling up fills free places without moving what is there', () {
    final low = pick(wed, level: 1);
    expect(low.avatars, isEmpty);
    final high = pick(wed, level: 7, saved: low);
    expect(high.rings.take(low.rings.length), low.rings);
    expect(high.weekly, low.weekly);
    expect(high.avatars, hasLength(3));
  });

  test('a rare found mid-day never doubles an item already on a shelf', () {
    final saved = ShopPicks(day: '2026-12-23', week: '2026-12-21', rings: ['mint']);
    final only = [for (final i in shopCatalogue()) if (i.id == 'mint') i];
    expect(pick(wed, items: only, saved: saved).weekly, isNull);
  });

  test('an item taken off sale leaves a saved pick', () {
    final saved = ShopPicks(day: '2026-12-23', week: '2026-12-21', weekly: 'gone', rings: ['gone2']);
    final p = pick(wed, saved: saved);
    expect(p.weekly, isNot('gone'));
    expect(p.rings, isNot(contains('gone2')));
  });

  test('fewer than three shows what there is; no rare is null', () {
    final few = [for (final i in shopCatalogue()) if (i.id == 'rose' || i.id == 'violet') i];
    final p = pick(wed, items: few);
    expect(p.rings.toSet(), {'rose', 'violet'});
    expect(p.avatars, isEmpty);
    expect(p.weekly, isNull);
  });

  test('an empty shelf tells locked, bought out and the last one apart', () {
    expect(emptyShelfText(shopCatalogue(), kShopAvatar, 1), 'More at level 3');
    expect(emptyShelfText(shopCatalogue(), kShopAvatar, 20), 'See this week\'s rare');
    final all = shopCatalogue(owned: {'alien', 'ninja', 'phoenix', 'unicorn', 'dragon'});
    expect(emptyShelfText(all, kShopAvatar, 1), 'You have them all');
  });

  test('the saved form reads back', () {
    final p = pick(wed);
    expect(ShopPicks.fromSaved(p.toSaved()).toSaved(), p.toSaved());
  });

  test('countdowns', () {
    expect(newPicksText(DateTime(2026, 12, 23, 18, 47, 30)), 'New picks in 5 h 13 m');
    expect(newPicksText(DateTime(2026, 12, 23, 23, 59, 59)), 'New picks in 0 h 1 m');
    expect(rareDaysLeft(DateTime(2026, 12, 21)), '7 days left');
    expect(rareDaysLeft(DateTime(2026, 12, 27)), 'Last day');
  });
}
