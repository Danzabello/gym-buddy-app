import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../data/avatar_catalog.dart';
import '../../services/coin_service.dart';
import '../../services/shop_picks.dart';
import '../../theme/app_theme.dart';
import '../../utils/run_once.dart';
import '../../widgets/avatars/animated_coach_max.dart';
import '../../widgets/coin_glyph.dart';
import 'purchase_animation.dart';
import 'shop_scene.dart';
import 'shop_shelf.dart';

/// What the Shop knows, shared with the fitting room so both follow the same
/// load.
typedef ShopData = ({List<ShopItem> items, int coins, int level});

/// How the fitting room fills a screen, from the owner's 390 x 844 mockup
/// (2026-12-24): the [stage]'s height below "Trying on", which makes the
/// preview 65 % of the width; the [bottom] margin under the footnote; and what
/// each [gap] gets on top of the mockup's. Height to spare goes to the gaps
/// and the margin alike. When there is too little the margin gives first, then
/// the stage, which shrinks by itself.
@visibleForTesting
({double stage, double bottom, double gap}) fittingRoomSpace(
    Size screen, EdgeInsets safe, double textScale) {
  final stage = 390 * (screen.width - 28) / 362;
  // Everything else at text size 1, from under the status bar to the footnote.
  // ponytail: how much larger text adds is an estimate; the stage and then the
  // scroll view take up what it misses.
  final words = 284.8 + 112 * math.max(0, textScale - 1);
  final spare = screen.height - safe.top - stage - words;
  final gap = math.max(0.0, spare - 122.6) / 4;
  return (stage: stage, bottom: math.max(safe.bottom + 10, math.min(spare, 122.6 + gap)), gap: gap);
}

/// Coach Max's size once he has taken over, on a screen of the mockup's size
/// or larger.
const kMaxLanded = 170.0;

/// Where Coach Max takes over a [screen], from the owner's 390 x 844 mockup
/// (2026-12-23): he lands at [land], [size] big, with his bubble from
/// [bubbleTop] and the new button [buttonHeight] high from [buttonTop]. When
/// the button has to sit higher (large text, a system bar) he moves up with it.
@visibleForTesting
({
  double k,
  Offset land,
  double size,
  double bubbleTop,
  double buttonTop,
  double buttonHeight,
}) takeoverSpace(Size screen, EdgeInsets safe, double textScale) {
  final k = screen.height / 844;
  final size = kMaxLanded * math.min(1.0, math.min(k, screen.width / 390));
  final buttonHeight = math.max(52.0, 24 + 24 * textScale);
  final buttonTop =
      math.min(766 * k, screen.height - math.max(safe.bottom, 10) - buttonHeight);
  final land = Offset(screen.width / 2, math.min(660 * k, buttonTop - 8 - 0.47 * size));
  return (
    k: k,
    land: land,
    size: size,
    bubbleTop: 478 * k - (660 * k - land.dy),
    buttonTop: buttonTop,
    buttonHeight: buttonHeight,
  );
}

/// One item, tried on: buy it, or put it on once owned. [onBuy] answers true
/// when the server took the coins, false when it did not (the Shop says so),
/// and null when there was nothing to buy any more. [onWear] answers whether
/// the item is on.
class FittingRoomPage extends StatefulWidget {
  const FittingRoomPage({
    super.key,
    required this.itemId,
    required this.data,
    required this.avatarId,
    required this.onBuy,
    required this.onWear,
    this.rare = false,
  });

  final String itemId;
  final ValueListenable<ShopData> data;
  final ValueListenable<String?> avatarId;
  final Future<bool?> Function(ShopItem) onBuy;
  final Future<bool> Function(ShopItem) onWear;

  /// It is this week's rare.
  final bool rare;

  @override
  State<FittingRoomPage> createState() => _FittingRoomPageState();
}

class _FittingRoomPageState extends State<FittingRoomPage> with TickerProviderStateMixin {
  final _once = RunOnce();
  final _pillKey = GlobalKey();
  final _maxKey = GlobalKey();
  final _scroll = ScrollController();

  /// Where the small Coach Max stood when he leapt.
  Offset? _leapt;

  /// The purchase, 0 to 1. At rest it is 0 before a purchase and 1 after;
  /// it waits at the end of the press for the server.
  late final AnimationController _clock;

  /// The spotlight's gentle pulse, there and back; halfway is its rest.
  late final _glow =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1800), value: 0.5);

  bool _busy = false;
  bool _worn = false;

  /// Buy was tapped, and the server has not said no.
  bool _paying = false;

  /// The server took the coins: Coach Max takes over.
  bool _sold = false;

  /// The balance before and after the purchase, while it is on its way: the
  /// pill follows these and not the data until the animation is over.
  ({int before, int after})? _coins;

  bool get _playing => _sold && _clock.isAnimating;

  @override
  void initState() {
    super.initState();
    _clock = AnimationController(vsync: this, duration: kPurchaseDuration)
      ..addStatusListener((s) {
        // Also said at the end of the press.
        if (s == AnimationStatus.completed && _clock.value == 1 && mounted) {
          setState(() => _coins = null);
        }
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _glow.value = 0.5;
    } else if (!_glow.isAnimating) {
      _glow.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _once.dispose();
    _glow.dispose();
    _clock.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _skip() {
    if (_playing) _clock.value = 1;
  }

  Future<void> _buy(ShopItem item) async {
    final before = widget.data.value.coins;
    final still = MediaQuery.disableAnimationsOf(context);
    setState(() {
      _busy = _paying = true;
      _coins = (before: before, after: before);
    });
    if (!still) {
      const press = kPurchasePress * 1000;
      _clock.animateTo(press / kPurchaseDuration.inMilliseconds,
          duration: Duration(milliseconds: press.round()));
    }
    final bought = await widget.onBuy(item);
    if (!mounted) return;
    if (bought != true) {
      _clock.value = 0;
      setState(() {
        _busy = _paying = false;
        _coins = null;
      });
      return;
    }
    final max = _maxKey.currentContext?.findRenderObject();
    setState(() {
      _busy = false;
      _sold = true;
      _coins = (before: before, after: before - item.cost);
      if (max is RenderBox) _leapt = max.localToGlobal(max.size.center(Offset.zero));
    });
    if (still) {
      _clock.value = 1;
    } else {
      _clock.forward(); // on from the press, wherever that is
    }
  }

  Future<void> _wear(ShopItem item) async {
    setState(() => _busy = true);
    final on = await widget.onWear(item);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _worn = on;
    });
    if (!on) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not put it on. Try again.')));
    }
  }

  bool _isOn(ShopItem item, String? avatarId) =>
      _worn ||
      (item.category == kShopAvatar
          ? avatarId == avatarIdForAsset(item.assetId)
          : item.isEquipped);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ShopColours.of(context).room,
      // A finger anywhere skips to the end, and still reaches what is under
      // it, so Back always leaves at once.
      body: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => _skip(),
        child: ListenableBuilder(
          listenable: Listenable.merge([widget.data, widget.avatarId]),
          builder: (context, _) => _page(context),
        ),
      ),
    );
  }

  double get _seconds => _clock.value * kPurchaseDuration.inMilliseconds / 1000;

  Widget _page(BuildContext context) {
    final data = widget.data.value;
    final item = data.items.where((i) => i.id == widget.itemId).firstOrNull;
    if (item == null) return const SafeArea(child: Align(alignment: Alignment.topLeft, child: BackButton()));
    final avatarId = widget.avatarId.value;
    final c = AppColors.of(context);
    final safe = MediaQuery.paddingOf(context);
    final screen = MediaQuery.sizeOf(context);
    final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final room = fittingRoomSpace(screen, safe, textScale);
    final taken = takeoverSpace(screen, safe, textScale);
    return Stack(
      children: [
        const Positioned.fill(child: FittingRoomWall()),
        Padding(
          padding: EdgeInsets.fromLTRB(safe.left + 14, safe.top, safe.right + 14, room.bottom),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(context, data),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) => SingleChildScrollView(
                    controller: _scroll,
                    // What Coach Max knocks away flies over the whole page,
                    // unless the words are too large to fit: then the ones out
                    // of sight must stay so.
                    clipBehavior: _sold && _scroll.position.maxScrollExtent == 0
                        ? Clip.none
                        : Clip.hardEdge,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: box.maxHeight),
                      // So the stage can take what the words leave it.
                      child: IntrinsicHeight(
                        child: AnimatedBuilder(
                          animation: _clock,
                          builder: (context, _) =>
                              _scene(context, item, data, avatarId, room.stage, room.gap),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(height: 10 + room.gap),
              AnimatedBuilder(
                animation: _clock,
                builder: (context, _) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _knocked(Knock.button, _mainButton(context, item, data, avatarId)),
                    const SizedBox(height: 10),
                    _knocked(
                      Knock.footnote,
                      Text('Bought items stay in your Wardrobe.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 12,
                              height: 1.2,
                              fontWeight: FontWeight.w600,
                              color: c.subtleText)),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (_sold)
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _clock,
              builder: (context, _) => _takeover(context, item, avatarId, screen, taken),
            ),
          ),
        PurchaseOverlay(
            clock: _clock, from: _pillKey, to: taken.land, size: taken.size, price: item.cost),
      ],
    );
  }

  /// [child] until Coach Max, once he has [_sold], knocks it off the page.
  Widget _knocked(Knock by, Widget child) => Knocked(by: by, s: _sold ? _seconds : 0, child: child);

  Widget _header(BuildContext context, ShopData data) {
    final c = AppColors.of(context);
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          // A 44 disc in a 48 square to tap; the disc lines up with the rest.
          Transform.translate(
            offset: const Offset(-2, 0),
            child: BackButton(
              style: IconButton.styleFrom(
                fixedSize: const Size.square(44),
                minimumSize: const Size.square(44),
                padding: EdgeInsets.zero,
                iconSize: 22,
                backgroundColor: c.claySurface,
                foregroundColor: c.readableForeground(c.claySurface),
                side: BorderSide(color: c.cardBorder),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Semantics(
              header: true,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text('Fitting room',
                    style: TextStyle(
                        fontSize: 22,
                        height: 1.2,
                        fontWeight: FontWeight.w900,
                        color: cs.onSurface)),
              ),
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.42, maxHeight: 48),
            child: _CoinsPill(key: _pillKey, clock: _clock, run: _coins, coins: data.coins),
          ),
        ],
      ),
    );
  }

  Widget _scene(BuildContext context, ShopItem item, ShopData data, String? avatarId,
      double stage, double gap) {
    final cs = Theme.of(context).colorScheme;
    final c = AppColors.of(context);
    final a = purchaseAt(_seconds);
    final short = item.cost - data.coins;
    final tooDear = !item.isOwned && !_paying && !_busy && short > 0;
    final line = tooDear
        ? '$short short. It is worth training for.'
        : item.isOwned && !_paying
            ? 'This one is yours already.'
            : 'Looking good!';
    return Column(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 11, 0, 5),
            child: Text('TRYING ON',
                semanticsLabel: 'Trying on',
                style: TextStyle(
                    fontSize: 12,
                    height: 1.2,
                    fontWeight: FontWeight.w900,
                    color: ShopColours.of(context).label)),
          ),
        ),
        // As big as the width allows, or as the words leave room for.
        Flexible(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: math.min(stage, 160), maxHeight: stage),
            child: Stack(children: [
              Positioned.fill(
                child: FittedBox(
                  child: SizedBox.fromSize(
                    size: _stage,
                    child: Stack(children: [
                      Positioned.fill(
                        // On its own layer: the pulse repaints nothing else.
                        child: RepaintBoundary(
                          child: CustomPaint(
                            key: const ValueKey('podium'),
                            painter: _PodiumPainter(_glow, ShopColours.of(context)),
                          ),
                        ),
                      ),
                      Align(
                        alignment: Alignment.topCenter,
                        child: Transform.translate(
                          offset: Offset(0, _circleTop - 26 * a.hop),
                          child: Semantics(
                            image: true,
                            label: item.name,
                            child: ShopPreview(
                                item: item,
                                avatarId: avatarId,
                                size: 252,
                                medal: true,
                                border: 10,
                                art: 232),
                          ),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ]),
          ),
        ),
        SizedBox(height: 6.6 + gap),
        MergeSemantics(
          child: Column(
            children: [
              _knocked(
                Knock.name,
                Text(item.name,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 24,
                        height: 1.2,
                        fontWeight: FontWeight.w900,
                        color: cs.onSurface)),
              ),
              _knocked(
                Knock.price,
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  children: [
                    if (widget.rare)
                      Text("This week's rare",
                          style: TextStyle(
                              fontSize: 13,
                              height: 1.2,
                              fontWeight: FontWeight.w700,
                              color: c.subtleText)),
                    DefaultTextStyle.merge(
                      style: const TextStyle(height: 1.2),
                      child: ShopPrice(
                          // It is the price that he knocks away.
                          item: _paying ? item.marked(owned: false, equipped: false) : item,
                          size: 20,
                          coin: 21),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: 6 + gap),
        Row(
          children: [
            SizedBox.square(
              key: _maxKey,
              dimension: 46,
              // Once sold he is the one in front.
              child: _sold
                  ? null
                  : AnimatedCoachMax(
                      size: 46,
                      mood: tooDear || _paying ? CoachMaxMood.idle : CoachMaxMood.happy,
                      shop: tooDear ? CoachMaxShop.short : CoachMaxShop.keeper,
                    ),
            ),
            const SizedBox(width: 4),
            Expanded(child: _knocked(Knock.bubble, ShopBubble(text: line, beside: true))),
          ],
        ),
      ],
    );
  }

  /// The stage below "Trying on" on the 390 wide mockup, and how far down it
  /// the preview starts.
  static const _stage = Size(362, 390);
  static const _circleTop = 50.6;

  /// Coach Max in front of everything he knocks away, then what he leaves: his
  /// bubble above him and the button to put the item on.
  Widget _takeover(
    BuildContext context,
    ShopItem item,
    String? avatarId,
    Size screen,
    ({
      double k,
      Offset land,
      double size,
      double bubbleTop,
      double buttonTop,
      double buttonHeight,
    }) to,
  ) {
    final a = purchaseAt(_seconds), m = maxAt(_seconds);
    final from = _leapt ?? Offset(37, 612 * to.k);
    final top = to.land.dy - 170 * to.k;
    final at = Offset(
      from.dx + (to.land.dx - from.dx) * m.across,
      from.dy + (top - from.dy) * m.up + (to.land.dy - top) * m.down - 34 * m.jump,
    );
    final size = 46 + (to.size - 46) * m.grown;
    final feet = 0.47 * to.size; // below his centre
    return Stack(
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: CustomPaint(
              painter: LandingDust(
                  _seconds, to.land + Offset(0, feet), ShopColours.of(context).roomInk),
            ),
          ),
        ),
        // Behind him, so a bubble that has to be small never hides his flame.
        if (a.bubble > 0)
          Positioned(
            left: 34,
            right: 34,
            top: to.bubbleTop - 60 * to.k,
            bottom: screen.height - (to.land.dy - to.size / 2),
            child: IgnorePointer(
              child: CustomSingleChildLayout(
                delegate: _From(60 * to.k),
                child: Transform.scale(
                  scale: a.bubble,
                  alignment: Alignment.bottomCenter,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SizedBox(
                      width: screen.width - 68,
                      child: const ShopBubble(
                          text: 'Ka-ching! Pleasure doing business.', wide: true),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (a.rise > 0)
          Positioned(
            left: 14,
            right: 14,
            top: screen.height + (to.buttonTop - screen.height) * a.rise,
            height: to.buttonHeight,
            child: _putOnButton(context, item, avatarId),
          ),
        Positioned.fromRect(
          rect: Rect.fromCenter(center: to.land, width: to.size, height: to.size),
          child: IgnorePointer(
            child: Transform.translate(
              offset: at - to.land,
              child: Transform.rotate(
                angle: m.tilt,
                child: Transform.scale(
                  scale: size / to.size,
                  child: Transform.scale(
                    alignment: const Alignment(0, 0.94), // his feet
                    scaleX: m.wide,
                    scaleY: m.tall,
                    child: AnimatedCoachMax(size: to.size, shop: m.face),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _putOnButton(BuildContext context, ShopItem item, String? avatarId) {
    final on = _isOn(item, avatarId);
    return ElevatedButton(
      onPressed: _playing || _busy || on ? null : () => _once.run(() => _wear(item)),
      style: _buttonStyle(context, busy: !on),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(on ? "You're wearing it" : 'Yours! Put it on',
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
      ),
    );
  }

  /// [busy]: disabled for now, so it keeps its colours.
  ButtonStyle _buttonStyle(BuildContext context, {required bool busy}) {
    final c = AppColors.of(context);
    final off = busy ? c.streakOrange : c.claySurface;
    return ElevatedButton.styleFrom(
      backgroundColor: c.streakOrange,
      foregroundColor: c.readableForeground(c.streakOrange),
      disabledBackgroundColor: off,
      disabledForegroundColor: c.readableForeground(off),
      minimumSize: const Size.fromHeight(52),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      elevation: 0,
    );
  }

  Widget _mainButton(BuildContext context, ShopItem item, ShopData data, String? avatarId) {
    final short = item.cost - data.coins;
    final buying = !item.isOwned || _paying;
    final on = !buying && _isOn(item, avatarId);
    final tooDear = buying && !_paying && short > 0;
    final label = tooDear
        ? '$short ${short == 1 ? 'coin' : 'coins'} short'
        : _paying
            ? 'Paying…'
            : buying
                ? 'Buy · ${item.cost} coins'
                : on
                    ? "You're wearing it"
                    : 'Put it on';
    final press = purchaseAt(_seconds).press;
    return Transform.scale(
      scaleX: 1 + 0.04 * press,
      scaleY: 1 - 0.16 * press,
      alignment: Alignment.bottomCenter,
      child: SizedBox(
        width: double.infinity,
        child: ElevatedButton(
          onPressed: _busy || _paying || on || tooDear
              ? null
              : () => _once.run(() => buying ? _buy(item) : _wear(item)),
          style: _buttonStyle(context, busy: _busy || _paying),
          child: Text(label,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        ),
      ),
    );
  }
}

/// Puts its child [top] down, or as much higher as keeps it inside.
class _From extends SingleChildLayoutDelegate {
  _From(this.top);
  final double top;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) => constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size child) =>
      Offset((size.width - child.width) / 2, math.min(top, size.height - child.height));

  @override
  bool shouldRelayout(_From old) => old.top != top;
}

/// The balance. While coins are on their way it runs from [run]'s before to
/// its after; otherwise it shows [coins].
class _CoinsPill extends StatelessWidget {
  const _CoinsPill({super.key, required this.clock, required this.run, required this.coins});

  final Animation<double> clock;
  final ({int before, int after})? run;
  final int coins;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final run = this.run;
    return Semantics(
      label: '${run?.after ?? coins} coins',
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: clock,
        builder: (_, child) => Transform.scale(
          scale: 1 + 0.12 * purchaseAt(clock.value * kPurchaseDuration.inMilliseconds / 1000).chip,
          alignment: Alignment.centerRight,
          child: child,
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: c.claySurface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: c.cardBorder),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                CoinGlyph(size: 20),
                const SizedBox(width: 7),
                AnimatedBuilder(
                  animation: clock,
                  builder: (context, _) {
                    final paid =
                        purchaseAt(clock.value * kPurchaseDuration.inMilliseconds / 1000).paid;
                    final shown = run == null
                        ? coins
                        : run.before - ((run.before - run.after) * paid).round();
                    return Text('$shown',
                        style: TextStyle(
                            fontSize: 17,
                            height: 1.2,
                            fontWeight: FontWeight.w800,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: c.readableForeground(c.claySurface)));
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The spotlight from above and the podium the item floats over, from the
/// owner's mockup (2026-12-24): its stage is 362 x 420, the top 30 of which are
/// the row "Trying on" is in. The podium is narrower than the preview.
class _PodiumPainter extends CustomPainter {
  _PodiumPainter(this.glow, this.c) : super(repaint: glow);

  final Animation<double> glow;
  final ShopColours c;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.translate(0, size.height - 420);
    final beam = Path()
      ..moveTo(150, 0)
      ..lineTo(212, 0)
      ..lineTo(330, 390)
      ..lineTo(32, 390)
      ..close();
    final light = 0.07 + 0.06 * Curves.easeInOut.transform(glow.value); // 0.10 at rest
    canvas.drawPath(beam, Paint()..color = c.gold.withValues(alpha: light));
    void disc(double y, double rx, double ry, Color color) => canvas.drawOval(
        Rect.fromCenter(center: Offset(181, y), width: 2 * rx, height: 2 * ry),
        Paint()..color = color);
    disc(380, 118, 22, c.podiumShadow);
    disc(373, 100, 15, c.medal);
  }

  @override
  bool shouldRepaint(_PodiumPainter old) =>
      old.c.gold != c.gold || old.c.medal != c.medal || old.c.podiumShadow != c.podiumShadow;
}
