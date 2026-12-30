import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../theme/accent_theme_provider.dart';
import '../theme/app_theme.dart';
import 'coin_glyph.dart';
import 'header_motion.dart';
import 'user_avatar.dart';

/// What every tab's header shows, owned by the home shell: the coin and XP
/// motion (driven by the dashboard's header sync), the avatar, and the taps.
class AppHeaderScope extends InheritedWidget {
  const AppHeaderScope({
    super.key,
    required this.motion,
    required this.avatarId,
    required this.onAvatarTap,
    required this.onCoinsTap,
    this.onAvatarChanged,
    required super.child,
  });

  final HeaderMotion motion;
  final ValueListenable<String?> avatarId;
  final VoidCallback onAvatarTap;
  final VoidCallback onCoinsTap;

  /// Reads the header's avatar again, after a tab put another one on.
  final VoidCallback? onAvatarChanged;

  static AppHeaderScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppHeaderScope>();

  @override
  bool updateShouldNotify(AppHeaderScope old) =>
      motion != old.motion ||
      avatarId != old.avatarId ||
      onAvatarTap != old.onAvatarTap ||
      onCoinsTap != old.onCoinsTap ||
      onAvatarChanged != old.onAvatarChanged;
}

/// Icon colour for the header. It sits directly on the page background, not a
/// clay slab, so ink is measured against the true background.
Color headerInk(BuildContext context) {
  final bg =
      context.watch<AccentThemeProvider?>()?.palette.background ??
      Theme.of(context).scaffoldBackgroundColor;
  return AppColors.of(context).readableForeground(bg);
}

/// The raised clay disc every round header control uses. [icon] draws a
/// 22 px icon in [headerInk]; [child] replaces it.
class HeaderCircleButton extends StatelessWidget {
  const HeaderCircleButton({
    super.key,
    this.size = 48,
    this.icon,
    this.child,
    this.onTap,
    this.tooltip,
  });

  final double size;
  final IconData? icon;
  final Widget? child;
  final VoidCallback? onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final button = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          colors: [c.claySurfaceLight, c.claySurface],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: c.clayShadow(),
      ),
      child: Center(
        child: child ?? Icon(icon, color: headerInk(context), size: 22),
      ),
    );
    // A smaller disc keeps its look but gets a 48 px square to tap.
    final hit = size < 48
        ? SizedBox.square(dimension: 48, child: Center(child: button))
        : button;
    return Semantics(
      button: true,
      label: tooltip,
      onTap: onTap,
      excludeSemantics: tooltip != null,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: tooltip == null ? hit : Tooltip(message: tooltip, child: hit),
      ),
    );
  }
}

/// The header at the top of Streaks, Buddies, Schedule and Shop: avatar (opens
/// Profile), coins pill (opens coin history), the tab's [actions], and the XP
/// bar under them once a level is known. Full size, never collapses. [title]
/// is announced as the screen's heading and never drawn.
class AppHeader extends StatelessWidget {
  const AppHeader({super.key, required this.title, required this.actions});

  final String title;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    // Null only where a page is pumped on its own (tests): heading and
    // actions, no numbers.
    final scope = AppHeaderScope.maybeOf(context);
    return RepaintBoundary(
      child: Padding(
        // 15 on the left: the avatar's 48 px tap square starts there, so the
        // 38 px disc inside it still sits at 20.
        padding: const EdgeInsets.fromLTRB(15, 10, 20, 10),
        child: Stack(
          children: [
            Positioned.fill(
              child: Semantics(
                container: true,
                header: true,
                label: title,
                child: const SizedBox.expand(),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    if (scope != null) ...[
                      HeaderCircleButton(
                        size: 38,
                        tooltip: 'Profile',
                        onTap: scope.onAvatarTap,
                        child: ClipOval(
                          child: ValueListenableBuilder<String?>(
                            valueListenable: scope.avatarId,
                            builder: (_, id, _) =>
                                UserAvatar(avatarId: id ?? 'lion', size: 32),
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      // Only as wide as it needs; at very large text the
                      // number shrinks rather than push the actions out.
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: _CoinsPill(scope: scope),
                        ),
                      ),
                    ] else
                      const Spacer(),
                    for (var i = 0; i < actions.length; i++) ...[
                      if (i > 0) const SizedBox(width: 10),
                      actions[i],
                    ],
                  ],
                ),
                if (scope != null)
                  ListenableBuilder(
                    listenable: scope.motion,
                    builder: (context, _) {
                      final motion = scope.motion;
                      final level = motion.target;
                      if (!motion.ready || level == null) {
                        return const SizedBox.shrink();
                      }
                      return Padding(
                        padding: const EdgeInsets.only(left: 5, top: 10),
                        // Its own node, not merged into the page's.
                        child: Semantics(
                          container: true,
                          child: HeaderXpRow(
                            motion: motion,
                            semanticLabel: headerSemanticLabel(
                              motion.coinTarget,
                              level,
                            ),
                            track: c.claySurface,
                            fill:
                                c.streakOrange, // D11: the XP bar stays orange
                            textColor: c.inkMuted,
                            popColor: c.warn, // gold stand-in
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _CoinsPill extends StatelessWidget {
  const _CoinsPill({required this.scope});

  final AppHeaderScope scope;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final palette = context.watch<AccentThemeProvider?>()?.palette;
    final motion = scope.motion;
    return ListenableBuilder(
      listenable: motion,
      builder: (context, child) => Semantics(
        button: true,
        label: '${motion.ready ? 'Coins ${motion.coinTarget}' : 'Coins, not loaded'}. Opens coin history',
        excludeSemantics: true,
        onTap: scope.onCoinsTap,
        child: child,
      ),
      child: GestureDetector(
        onTap: scope.onCoinsTap,
        behavior: HitTestBehavior.opaque,
        // The pill is about 36 px tall; the tap area is 48.
        child: SizedBox(
          height: 48,
          child: Center(
            widthFactor: 1,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [c.claySurfaceLight, c.claySurface],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: c.clayShadow(),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      HeaderCoinFlip(
                        motion: motion,
                        child: CoinGlyph(size: 16),
                      ),
                      const SizedBox(width: 7),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: HeaderCoinCount(
                            motion: motion,
                            style: TextStyle(
                              color: headerInk(context),
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                // Credit pulse: a 2 px outline just outside the pill.
                Positioned(
                  left: -2,
                  top: -2,
                  right: -2,
                  bottom: -2,
                  child: HeaderCoinRing(
                    motion: motion,
                    color:
                        palette?.accentIcon ??
                        Theme.of(context).colorScheme.primary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
