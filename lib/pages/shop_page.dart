import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../theme/app_theme.dart';
import '../theme/accent_theme_provider.dart';
import '../services/coin_service.dart';
import '../services/economy_sync.dart';
import '../services/shop_picks.dart';
import '../services/tab_refresh.dart';
import '../services/saved_copy.dart';
import '../services/level_service.dart';
import '../utils/app_dates.dart';
import '../utils/run_once.dart';
import '../widgets/app_header.dart';
import '../widgets/avatars/animated_coach_max.dart';
import '../widgets/tab_keep_alive.dart';
import 'shop/fitting_room_page.dart';
import 'shop/shop_scene.dart';
import 'shop/shop_shelf.dart';
import 'wardrobe/wardrobe_page.dart';

/// What the Shop saves after a load, or null when any of its three reads
/// failed: a failed balance read must never be saved as 0 (the saved balance
/// stays), nor an empty shop or a missing level.
@visibleForTesting
Map<String, dynamic>? shopSavedPayload({
  required List<ShopItem> items,
  required int? balance,
  required int? level,
}) {
  if (items.isEmpty || balance == null || level == null) return null;
  return {
    'items': [for (final i in items) i.toSaved()],
    'coins': balance,
    'level': level,
  };
}

/// The Shop: a rare item for the week, three avatars and three rings for the
/// day ([shopPicks]). A tap opens the item's [FittingRoomPage].
class ShopPage extends StatefulWidget {
  const ShopPage({super.key, this.now = DateTime.now});

  /// The clock, for tests.
  final DateTime Function() now;

  /// The Shop has shown its medals since the app was launched, so they have
  /// had their one drop. Static: signing out and in is not a launch.
  @visibleForTesting
  static bool opened = false;

  @override
  State<ShopPage> createState() => _ShopPageState();
}

class _ShopPageState extends State<ShopPage>
    with TickerProviderStateMixin, AutomaticKeepAliveClientMixin, TabKeepAlive {
  @override
  AppTab get tab => AppTab.shop;

  @override
  void refreshInBackground() => _loadData(showLoading: false);

  final CoinService _coinService = CoinService();

  /// The catalogue, balance and level, shared with an open fitting room.
  final _data = ValueNotifier<ShopData>((items: const [], coins: 0, level: 1));

  /// What is on show; null until the picks for now are known.
  ShopPicks? _picks;
  bool _isLoading = true;

  /// Items, balance and level are all known, from the saved copy or a load:
  /// until then nothing is picked, so nobody is shown a level 1 shop with 0
  /// coins because a read failed.
  bool _known = false;

  /// A load this session answered items and level, so the picks may be saved.
  bool _fresh = false;
  final _once = RunOnce();

  /// The rare's shine: once per visit.
  late final AnimationController _entrance;
  bool _entered = false;

  /// What the medals still have to do, or are doing: [_motion] stands at 0
  /// until the Shop is on screen, runs once, and ends it.
  MedalMotion _move = MedalMotion.none;
  late final AnimationController _motion;

  /// The picks the medals turn from, during a spin.
  ShopPicks? _before;

  /// The medals' endless sway.
  late final AnimationController _sway;

  /// An item is being opened: Coach Max is happy about it.
  bool _opening = false;

  /// Stands in for the shell's avatar where a page is pumped on its own.
  final _noAvatar = ValueNotifier<String?>(null);

  /// Ends when the first refresh does (loaded or failed). While the page
  /// shows the saved copy, a purchase waits for it, at most about 3 s.
  final _firstRefresh = Completer<void>();

  @override
  void initState() {
    super.initState();
    _entrance = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));
    _motion = AnimationController(vsync: this)
      ..addStatusListener((s) {
        if (s != AnimationStatus.completed || !mounted) return;
        setState(() {
          _move = MedalMotion.none;
          _before = null;
        });
      });
    _sway = AnimationController(vsync: this, duration: const Duration(milliseconds: 4200));
    final saved = _restoreSaved();
    _loadData(saved: saved);
    EconomySync.instance.numbers.addListener(_onEconomyChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _runMedals(); // reduced motion may have been switched
  }

  @override
  void onTabShown() {
    _entered = false;
    if (!MediaQuery.disableAnimationsOf(context)) _entrance.value = 0;
    if (!_isLoading) _repick(); // else the load does, when it lands
  }

  /// Also a resume, where the countdown's timer can be late by a phone's sleep.
  @override
  void onTabSettled() {
    if (!_isLoading) _repick();
  }

  @override
  void onTabHidden() {
    // A nav tap that only crossed the Shop: the drop or spin waits for a real
    // visit. After more than that, it is over.
    if (_motion.isAnimating) {
      final seen = _motion.lastElapsedDuration ?? Duration.zero;
      _motion.value = seen < const Duration(milliseconds: 350) ? 0 : 1;
    }
    _runMedals();
  }

  /// Runs what the medals owe, and their sway, while the Shop is the tab on
  /// screen. Behind a pushed page [TickerMode] holds both, and in the
  /// background no frames are made.
  void _runMedals() {
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (reduced && _move != MedalMotion.none) _motion.value = 1;
    if (reduced || !tabShown || _picks == null || !_known) return _sway.stop();
    if (!_sway.isAnimating) _sway.repeat();
    if (_move != MedalMotion.none && !_motion.isAnimating) _motion.forward(from: 0);
  }

  /// Coins or level changed (a check-in, an achievement, a coin row). The
  /// balance takes the same server numbers the header follows, shown or not,
  /// so "can afford" matches the header. Hidden, the tab is also refetched on
  /// a show once the data is more than 2 minutes old. A finished check-in
  /// marks it stale outright (applyFinishResult).
  void _onEconomyChanged() {
    final n = EconomySync.instance.numbers.value;
    if (n != null && mounted) _setData(coins: n.coins);
    if (!tabShown) markDirty({AppTab.shop});
  }

  @override
  void dispose() {
    EconomySync.instance.numbers.removeListener(_onEconomyChanged);
    _once.dispose();
    _entrance.dispose();
    _motion.dispose();
    _sway.dispose();
    _data.dispose();
    _noAvatar.dispose();
    super.dispose();
  }

  void _setData({List<ShopItem>? items, int? coins, int? level}) {
    final d = _data.value;
    _data.value =
        (items: items ?? d.items, coins: coins ?? d.coins, level: level ?? d.level);
  }

  /// Today's picks from what is known now, keeping those already on show.
  /// They are saved only once a load has answered.
  void _repick() {
    if (!mounted || !_known) return;
    final uid = SavedCopy.uid;
    final picks = shopPicks(
      items: _data.value.items,
      level: _data.value.level,
      uid: uid ?? '',
      now: widget.now(),
      saved: _picks,
    );
    final move = medalMotion(
      shown: _picks,
      next: picks,
      opened: ShopPage.opened,
      reduced: MediaQuery.disableAnimationsOf(context),
    );
    ShopPage.opened = true;
    if (move != MedalMotion.none) {
      if (move == MedalMotion.spin) _before ??= _picks;
      _move = move;
      _motion.duration = move == MedalMotion.spin ? kMedalSpin : kMedalDrop;
      _motion.value = 0;
    }
    setState(() => _picks = picks);
    _runMedals();
    if (_fresh) unawaited(picks.save(uid));
  }

  /// First paint from the saved copy: catalogue, owned items, balance and
  /// level, but only with picks saved earlier today: new ones wait for the
  /// load, or they could move when it lands. A load that finished first wins.
  Future<void> _restoreSaved() async {
    final (picks, saved) = await (
      ShopPicks.read(SavedCopy.uid),
      SavedCopy.read<ShopData>(
        SavedCopy.uid,
        'shop',
        maxAge: kSavedMaxAgeShop,
        parse: (d) {
          final m = d as Map<String, dynamic>;
          final items = [
            for (final i in m['items'] as List)
              ShopItem.fromSaved(Map<String, dynamic>.from(i as Map)),
          ];
          if (items.isEmpty) throw const FormatException('no items saved');
          return (items: items, coins: m['coins'] as int, level: m['level'] as int);
        },
      ),
    ).wait;
    if (!mounted) return;
    _picks = picks;
    if (saved == null || _firstRefresh.isCompleted) return;
    _data.value = saved;
    _known = true;
    if (picks == null || picks.day != localDateString(widget.now())) return;
    _repick();
    setState(() => _isLoading = false);
  }

  /// [showLoading] false (keep-alive refreshes) keeps the shelves on screen.
  /// [saved]: the first load waits for the saved picks before it picks.
  Future<void> _loadData({bool showLoading = true, Future<void>? saved}) =>
      refreshState.track(() async {
        try {
          if (showLoading && saved == null) setState(() => _isLoading = true);
          final (balance, items, levelInfo, _) = await (
            _coinService.getBalanceOrNull(),
            _coinService.getShopItems(),
            LevelService().getLevelInfo(),
            saved ?? Future<void>.value(),
          ).wait;
          if (mounted) {
            // The shop is never empty and a level read fails as null, so
            // either means the read failed: what is on screen stays. A failed
            // balance read keeps the balance shown, as it never says 0.
            _setData(
              items: items.isEmpty ? null : items,
              coins: balance,
              level: levelInfo?.level,
            );
            if (items.isNotEmpty && levelInfo != null) {
              _fresh = true;
              if (balance != null) _known = true;
            }
            _repick();
            setState(() => _isLoading = false);
          }
          if (items.isEmpty || !_known) refreshState.failed();
          final payload =
              shopSavedPayload(items: items, balance: balance, level: levelInfo?.level);
          if (payload != null) {
            unawaited(SavedCopy.write(SavedCopy.uid, 'shop', payload, zone: profileZone));
          }
        } finally {
          if (!_firstRefresh.isCompleted) _firstRefresh.complete();
        }
      });

  ShopItem? _item(String? id) => _data.value.items.where((i) => i.id == id).firstOrNull;

  /// The fitting room's Buy. True: bought. False: the server said no, or could
  /// not be reached, and the user has been told. Null: nothing to buy (owned
  /// by now, or no longer affordable), which the fitting room then shows.
  Future<bool?> _buy(ShopItem tapped) async {
    // Still showing the saved copy: wait for the first refresh (at most
    // about 3 s), then act on what it brought. The server decides either way.
    await awaitConfirmed(_firstRefresh.future);
    if (!mounted) return null;
    final item = _item(tapped.id) ?? tapped;
    // Achievement-gated items are auto-granted by a DB trigger, never bought,
    // and level-locked items aren't actionable until the user levels up.
    if (item.isOwned ||
        item.unlockAchievementId != null ||
        _data.value.level < item.unlockLevel ||
        _data.value.coins < item.cost) {
      return null;
    }
    final before = _data.value.coins;
    final success = await _coinService.purchaseItem(
      itemId: item.id,
      cost: item.cost,
      itemName: item.name,
    );
    if (!mounted) return success;
    if (success) {
      _setData(
        coins: before - item.cost,
        items: [
          for (final i in _data.value.items)
            i.id == item.id ? i.marked(owned: true, equipped: false) : i,
        ],
      );
      setState(() {});
    } else {
      showTabSnackBar(
        SnackBar(
            content: const Text('Purchase failed. Try again.'),
            backgroundColor: context.read<AccentThemeProvider>().palette.statusDanger),
      );
    }
    unawaited(_loadData(showLoading: false));
    return success;
  }

  /// The fitting room's Put it on.
  Future<bool> _wear(ShopItem item) async {
    final onAvatarChanged = AppHeaderScope.maybeOf(context)?.onAvatarChanged;
    if (!await _coinService.wearItem(item)) return false;
    if (!mounted) return true;
    _setData(items: [
      for (final i in _data.value.items)
        i.category == item.category ? i.marked(owned: i.isOwned, equipped: i.id == item.id) : i,
    ]);
    if (item.category == kShopAvatar) onAvatarChanged?.call();
    unawaited(_loadData(showLoading: false));
    return true;
  }

  void _open(ShopItem item) => _once.run(() async {
        final avatar = AppHeaderScope.maybeOf(context)?.avatarId ?? _noAvatar;
        setState(() => _opening = true);
        await Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => FittingRoomPage(
              itemId: item.id,
              rare: item.id == _picks?.weekly,
              data: _data,
              avatarId: avatar,
              onBuy: _buy,
              onWear: _wear,
            ),
          ),
        );
        if (mounted) setState(() => _opening = false);
      });

  void _openWardrobe() => _once.run(() async {
        final onAvatarChanged = AppHeaderScope.maybeOf(context)?.onAvatarChanged;
        final saved = await Navigator.push<bool>(
          context,
          MaterialPageRoute(builder: (_) => const WardrobePage()),
        );
        if (saved != true || !mounted) return;
        onAvatarChanged?.call();
        unawaited(_loadData(showLoading: false));
      });

  /// Plays the shine once the shelves are there, or jumps to its end.
  void _enter() {
    if (_entered) return;
    _entered = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      MediaQuery.disableAnimationsOf(context) ? _entrance.value = 1 : _entrance.forward(from: 0);
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context); // keep-alive
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: AppColors.of(context).sectionBackground,
      body: Stack(
        children: [
          const Positioned.fill(child: ShopStripes()),
          SafeArea(
            bottom: false,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ShopHeaderColours(
                child: AppHeader(title: 'Shop', actions: [
                  HeaderCircleButton(
                    icon: Icons.inventory_2_outlined,
                    tooltip: 'Wardrobe',
                    onTap: _openWardrobe,
                  ),
                ]),
              ),
              Expanded(
                // The shelves scroll away behind the awning.
                child: Stack(children: [
                  Positioned.fill(
                    child: _isLoading
                        ? const Center(child: CircularProgressIndicator())
                        : !_known || _picks == null
                            ? Center(
                                child: Column(mainAxisSize: MainAxisSize.min, children: [
                                  Text('Could not load the Shop',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(fontSize: 16, color: cs.onSurface)),
                                  TextButton(
                                    onPressed: _loadData,
                                    style: TextButton.styleFrom(foregroundColor: cs.onSurface),
                                    child: const Text('Try again',
                                        style: TextStyle(
                                            fontSize: 15, fontWeight: FontWeight.w700)),
                                  ),
                                ]),
                              )
                            : _shelves(context, _picks!),
                  ),
                  const Positioned(top: 0, left: 0, right: 0, child: ShopAwning()),
                ]),
              ),
            ]),
          ),
        ],
      ),
    );
  }

  Widget _shelves(BuildContext context, ShopPicks picks) {
    if (tabShown) _enter();
    final avatar = AppHeaderScope.maybeOf(context)?.avatarId ?? _noAvatar;
    final rare = _item(picks.weekly);
    final before = _before;
    final rareBefore =
        before == null || before.week == picks.week ? null : _item(before.weekly);
    final sway = MediaQuery.disableAnimationsOf(context) ? null : _sway;
    return ValueListenableBuilder<String?>(
      valueListenable: avatar,
      builder: (context, avatarId, _) {
        List<ShopItem> found(List<String>? ids) => [for (final id in ids ?? const []) ?_item(id)];
        ShopShelf shelf(
            String title, String category, List<String> ids, List<String>? before, int first) {
          return ShopShelf(
            title: title,
            items: found(ids),
            before: found(before),
            emptyText: emptyShelfText(_data.value.items, category, _data.value.level),
            avatarId: avatarId,
            move: _move,
            motion: _motion,
            sway: sway,
            firstMedal: first,
            onTap: _open,
          );
        }

        return RefreshIndicator(
          onRefresh: () => _loadData(showLoading: false),
          edgeOffset: ShopAwning.height, // the spinner shows below the awning
          // Not a lazy list: the countdown has to run wherever it is scrolled.
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            // The nav bar floats over the body (extendBody), so reserve its
            // height or the last line hides under it.
            padding: EdgeInsets.fromLTRB(
              16, ShopAwning.height + 14, 16,
              16 + 62 + MediaQuery.paddingOf(context).bottom,
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (rare != null) ...[
                AnimatedBuilder(
                  animation: _motion,
                  builder: (_, _) {
                    final spin = rareBefore == null
                        ? (turn: 0.0, changed: true)
                        : medalSpin(_motion.value, 0);
                    final item = spin.changed ? rare : rareBefore!;
                    return RareCard(
                      item: item,
                      avatarId: avatarId,
                      daysLeft: rareDaysLeft(widget.now()),
                      entrance: _entrance,
                      turn: spin.turn,
                      onTap: () => _open(item),
                    );
                  },
                ),
                const SizedBox(height: 16),
              ],
              const ShopBubble(text: 'Fresh picks today!'),
              Center(
                child: AnimatedCoachMax(
                  size: 116,
                  mood: _opening ? CoachMaxMood.happy : CoachMaxMood.idle,
                  shop: CoachMaxShop.keeper,
                ),
              ),
              const SizedBox(height: 12),
              shelf('AVATARS', kShopAvatar, picks.avatars, before?.avatars, 0),
              const SizedBox(height: 22),
              shelf('RINGS', kShopRing, picks.rings, before?.rings, kShelfSize),
              const SizedBox(height: 20),
              NewPicksCountdown(now: widget.now, onNewDay: _repick),
            ]),
          ),
        );
      },
    );
  }
}
