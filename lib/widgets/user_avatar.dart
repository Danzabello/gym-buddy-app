import 'package:flutter/material.dart';

import '../data/avatar_catalog.dart';
import '../theme/app_theme.dart';
import 'avatars/avatar_art.dart';

/// Displays a user's avatar with emoji-based profile pictures
/// 
/// Usage:
/// ```dart
/// UserAvatar(
///   avatarId: 'lion',
///   size: 48,
/// )
/// ```
///
/// Species with illustration art (see [avatarArt]) show it instead of the
/// emoji, as a still frame by default. Pass `animated: true` for a hero spot
/// (profile, focused carousel slot) so only a few bears loop at once.
///
/// `bare` skips the circle and border, for spots that draw their own frame.
///
/// `semanticLabel` replaces the art's own label; pass '' when a parent
/// already announces who this is, so it isn't read twice.
class UserAvatar extends StatelessWidget {
  final String? avatarId;
  final double size;
  final bool animated;
  final bool bare;
  final String? semanticLabel;

  /// With no known [avatarId], the circle shows this name's first letter
  /// instead of the lion (P2 Leftovers_Small, fallback avatar).
  final String? name;

  const UserAvatar({
    super.key,
    this.avatarId,
    this.size = 40,
    this.animated = false,
    this.bare = false,
    this.semanticLabel,
    this.name,
  });
  
  @override
  Widget build(BuildContext context) {
    // Get emoji for the avatar ID, default to lion if not found
    final emoji = avatarEmoji(avatarId);

    final known = avatarCatalog.any((a) => a.id == avatarId);
    final initial = (name ?? '').trim();
    Widget face = avatarArt(avatarId, size: size, animate: animated) ??
        (!known && initial.isNotEmpty
            ? Text(initial.characters.first.toUpperCase(),
                style: TextStyle(
                    fontSize: size * 0.42,
                    fontWeight: FontWeight.w900,
                    color: Theme.of(context).colorScheme.onSurface))
            : Text(emoji,
                style: TextStyle(fontSize: size * (bare ? 0.54 : 0.6))));
    if (semanticLabel != null) {
      face = Semantics(
        label: semanticLabel,
        image: true,
        excludeSemantics: true,
        child: face,
      );
    }

    if (bare) return SizedBox.square(dimension: size, child: Center(child: face));

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.of(context).claySurface,
        shape: BoxShape.circle,
        border: Border.all(color: AppColors.of(context).claySurfaceLight, width: 2),
      ),
      child: Center(child: face),
    );
  }
}
