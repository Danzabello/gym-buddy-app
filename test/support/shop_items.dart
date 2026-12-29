import 'package:gym_buddy_app/services/coin_service.dart';

/// The live catalogue's shape (2026-12-22), with short ids.
List<ShopItem> shopCatalogue({Set<String> owned = const {}, String? equipped}) {
  ShopItem item(String id, String category, int cost,
          {int level = 1, String? hex, String? asset, String? gate, String? path, String? name}) =>
      ShopItem(
        id: id,
        name: name ?? '${id[0].toUpperCase()}${id.substring(1)}',
        description: '',
        category: category,
        cost: cost,
        emoji: '⭐',
        assetId: asset ?? id,
        isOwned: owned.contains(id) || id == 'owned_ring',
        isEquipped: id == equipped,
        unlockLevel: level,
        colorHex: hex,
        unlockAchievementId: gate,
        unlockPath: path,
      );
  ShopItem avatar(String id, int cost, int level) =>
      item(id, 'avatar', cost, level: level, asset: 'avatar_$id');
  ShopItem ring(String id, String name, int cost, String hex, {int level = 1}) =>
      item(id, 'ring_color', cost, level: level, hex: hex, name: '$name Ring');
  return [
    avatar('alien', 400, 3),
    avatar('ninja', 500, 4),
    avatar('phoenix', 500, 4),
    avatar('unicorn', 600, 5),
    avatar('dragon', 750, 7),
    avatar('mystery', 500, 1),
    item('shark', 'avatar', 350, level: 5, path: 'level'),
    item('eagle', 'avatar', 350, gate: 'a1', path: 'workout'),
    ring('coral', 'Coral', 150, '#FF6F5E', level: 2),
    ring('teal', 'Sky Teal', 250, '#3FC1C9', level: 4),
    ring('rose', 'Rose Quartz', 300, '#FF8FA3'),
    ring('violet', 'Violet Bloom', 300, '#9B5DE5'),
    ring('mint', 'Mint Frost', 350, '#6FE7DD'),
    ring('ocean', 'Ocean Blue', 350, '#2E86AB'),
    ring('sunflower', 'Sunflower Gold', 400, '#FFC93C', level: 6),
    ring('owned_ring', 'Owned', 350, '#FFFFFF'),
    item('crown', 'ring_color', 0, hex: '#FFD700', gate: 'a2'),
    item('frame', 'avatar_frame', 400),
    item('badge', 'badge', 100),
    item('streak', 'streak_emoji', 150),
  ];
}
