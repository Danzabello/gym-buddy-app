import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/avatar_catalog.dart';
import '../../services/coin_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/user_avatar.dart';
import 'wardrobe_selection_state.dart';
import 'wardrobe_tile.dart';

/// The avatars the user bought in the Shop, under the unlock tree. Only owned
/// ones are ever listed, so nothing here can look free; with none, nothing is
/// drawn. [load] is the test seam.
class BoughtAvatars extends StatefulWidget {
  const BoughtAvatars({super.key, this.load});

  final Future<List<ShopItem>> Function()? load;

  @override
  State<BoughtAvatars> createState() => _BoughtAvatarsState();
}

class _BoughtAvatarsState extends State<BoughtAvatars> {
  late final Future<List<ShopItem>> _items =
      (widget.load ?? () => CoinService().getShopItems(strict: true))();

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final selection = context.watch<WardrobeSelectionState>();
    return FutureBuilder(
      future: _items,
      builder: (context, snap) {
        if (snap.hasError) {
          return Text('Could not load the avatars you bought',
              textAlign: TextAlign.center, style: TextStyle(color: c.subtleText));
        }
        // Avatars on a tree path are the tree's own to show.
        final bought = [
          for (final i in snap.data ?? const <ShopItem>[])
            if (i.isOwned &&
                i.category == 'avatar' &&
                i.unlockPath == null &&
                avatarCatalog.any((a) => a.id == avatarIdForAsset(i.assetId)))
              avatarCatalogById(avatarIdForAsset(i.assetId)),
        ];
        if (bought.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Bought',
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: Theme.of(context).colorScheme.onSurface)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final a in bought)
                  Semantics(
                    button: true,
                    selected: selection.avatarId == a.id,
                    label: a.name,
                    excludeSemantics: true,
                    onTap: () => selection.setAvatar(a.id),
                    child: SizedBox(
                      width: 96,
                      child: WardrobeTile(
                        preview: UserAvatar(avatarId: a.id, size: 48),
                        label: a.name,
                        selected: selection.avatarId == a.id,
                        locked: false,
                        accentColor: c.avatarRing,
                        onTap: () => selection.setAvatar(a.id),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}
