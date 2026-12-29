import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../services/coin_service.dart';
import '../../services/shop_picks.dart';
import '../../theme/app_theme.dart';
import '../../utils/app_dates.dart';
import '../../widgets/coin_glyph.dart';
import 'shop_scene.dart';

/// What a screen reader hears for an item.
String shopItemLabel(ShopItem i) => '${i.name}, ${i.cost} coins${i.isOwned ? ', owned' : ''}';

/// The price, or Owned.
class ShopPrice extends StatelessWidget {
  const ShopPrice({super.key, required this.item, this.size = 13, this.coin});

  final ShopItem item;
  final double size;

  /// The coin's size; null: a little over [size].
  final double? coin;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
        fontSize: size,
        fontWeight: FontWeight.w800,
        color: Theme.of(context).colorScheme.onSurface);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: item.isOwned
            ? [
                Icon(Icons.check_circle_rounded,
                    size: size + 3, color: AppColors.of(context).successGreen),
                const SizedBox(width: 4),
                Text('Owned', style: style),
              ]
            : [
                CoinGlyph(size: coin ?? size + 2),
                const SizedBox(width: 4),
                Text('${item.cost}', semanticsLabel: '${item.cost} coins', style: style),
              ],
      ),
    );
  }
}

/// "This week's rare": a coral card with one shine across it, driven by the
/// page's [entrance]. [turn] is its preview's angle while a new rare comes in.
class RareCard extends StatelessWidget {
  const RareCard({
    super.key,
    required this.item,
    required this.avatarId,
    required this.daysLeft,
    required this.entrance,
    required this.onTap,
    this.turn = 0,
  });

  final ShopItem item;
  final String? avatarId;
  final String daysLeft;
  final Animation<double> entrance;
  final double turn;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = ShopColours.of(context);
    final c = AppColors.of(context);
    return Semantics(
      button: true,
      label: "This week's rare, ${shopItemLabel(item)}, $daysLeft",
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            gradient: LinearGradient(
                begin: Alignment.topLeft, end: Alignment.bottomRight, colors: s.rareCard),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [BoxShadow(color: s.rare.withValues(alpha: 0.35), blurRadius: 16)],
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: s.rare, width: 2),
          ),
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    _Turned(
                      turn: turn,
                      child: ShopPreview(item: item, avatarId: avatarId, size: 76),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text("This week's rare",
                              style: TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.w700, color: c.subtleText)),
                          Text(item.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: 19, fontWeight: FontWeight.w900, color: s.ink)),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 12,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              ShopPrice(item: item, size: 15),
                              Text(daysLeft,
                                  style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: c.subtleText)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedBuilder(
                    animation: entrance,
                    builder: (_, _) => CustomPaint(painter: _ShinePainter(entrance.value)),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One slanted band of light, left to right. Nothing at rest.
class _ShinePainter extends CustomPainter {
  _ShinePainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    if (t <= 0 || t >= 1) return;
    final x = -80 + (size.width + 160) * Curves.easeInOut.transform(t);
    final band = Path()
      ..moveTo(x, 0)
      ..relativeLineTo(34, 0)
      ..relativeLineTo(-30, size.height)
      ..relativeLineTo(-34, 0)
      ..close();
    canvas.drawPath(band, Paint()..color = Colors.white.withValues(alpha: 0.28));
  }

  @override
  bool shouldRepaint(_ShinePainter old) => old.t != t;
}

/// What the medals do when picks go on show, besides swaying.
enum MedalMotion { none, drop, spin }

/// [shown] is what was on show before [next], in this launch or an earlier
/// one. New picks turn the medals; otherwise they drop in the first time the
/// Shop opens after a launch ([opened] false), and never again.
MedalMotion medalMotion({
  required ShopPicks? shown,
  required ShopPicks next,
  required bool opened,
  required bool reduced,
}) {
  if (reduced) return MedalMotion.none;
  if (shown != null && shown.day != next.day) return MedalMotion.spin;
  return opened ? MedalMotion.none : MedalMotion.drop;
}

const kMedalDrop = Duration(milliseconds: 1800);
const kMedalSpin = Duration(milliseconds: 2200);

/// Medal [i]'s [drop] (1 high up, 0 in place) and [swing] in radians at
/// progress [t] of [kMedalDrop]. Both are exactly 0 at the end. [settled] is
/// how far the swing is over, 0 to 1: the sway comes in with it.
@visibleForTesting
({double drop, double swing, double settled}) medalEntrance(double t, int i) {
  final u = ((t - i * 0.08) / 0.6).clamp(0.0, 1.0);
  final fall = (u / 0.3).clamp(0.0, 1.0);
  if (fall < 1) return (drop: 1 - Curves.easeIn.transform(fall), swing: 0, settled: 0);
  final v = (u - 0.3) / 0.7;
  return (
    drop: 0,
    swing: 0.24 * (1 - v) * (1 - v) * math.sin(v * 4 * math.pi),
    settled: v,
  );
}

/// Medal [i] at progress [t] of [kMedalSpin]: 0.7 s for its one full turn,
/// 0.3 s after the one to its left. [changed]: it has been edge-on, so it is
/// the new item. [turn] is the angle to draw at, never past edge-on: the back
/// is a front too, so nothing is ever mirrored.
({double turn, bool changed}) medalSpin(double t, int i) {
  final s = t * kMedalSpin.inMilliseconds / 1000;
  final a = 2 * math.pi * Curves.easeInOut.transform(((s - 0.3 * i) / 0.7).clamp(0.0, 1.0));
  return (turn: a - math.pi * (a / math.pi).round(), changed: a >= math.pi / 2);
}

/// Medal [i]'s sway in radians at [t] of its loop: 2.5 degrees each way, each
/// medal a little behind the one before.
@visibleForTesting
double medalSway(double t, int i) =>
    2.5 * math.pi / 180 * math.sin(2 * math.pi * t - i * 0.7);

/// [child] turned by [turn] on its vertical axis.
class _Turned extends StatelessWidget {
  const _Turned({required this.turn, required this.child});

  final double turn;
  final Widget child;

  @override
  Widget build(BuildContext context) => Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 0.0015)
          ..rotateY(turn),
        child: child,
      );
}

/// One shelf: a gold rail with up to three round items on ribbons. [motion]
/// runs [move] once; [sway] loops, and is null for reduced motion.
class ShopShelf extends StatelessWidget {
  const ShopShelf({
    super.key,
    required this.title,
    required this.items,
    required this.emptyText,
    required this.avatarId,
    required this.move,
    required this.motion,
    required this.sway,
    required this.firstMedal,
    required this.onTap,
    this.before = const [],
  });

  final String title;
  final List<ShopItem> items;

  /// What the medals show until they are edge-on, while [move] is a spin.
  final List<ShopItem> before;
  final String emptyText;
  final String? avatarId;
  final MedalMotion move;
  final Animation<double> motion;
  final Animation<double>? sway;

  /// This shelf's first place in the drop and spin order.
  final int firstMedal;
  final void Function(ShopItem) onTap;

  @override
  Widget build(BuildContext context) {
    final s = ShopColours.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(title,
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w900, letterSpacing: 1.6, color: s.ink)),
        ),
        const SizedBox(height: 6),
        CustomPaint(size: const Size(double.infinity, 12), painter: _RailPainter(s)),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text(emptyText,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: s.ink)),
          )
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < kShelfSize; i++)
                Expanded(
                  child: AnimatedBuilder(
                    animation: motion,
                    builder: (_, _) {
                      final spin = move == MedalMotion.spin
                          ? medalSpin(motion.value, firstMedal + i)
                          : (turn: 0.0, changed: true);
                      final item = (spin.changed ? items : before).elementAtOrNull(i);
                      if (item == null) return const SizedBox.shrink();
                      return _Medal(
                        item: item,
                        avatarId: avatarId,
                        entrance: move == MedalMotion.drop
                            ? medalEntrance(motion.value, firstMedal + i)
                            : (drop: 0, swing: 0, settled: 1),
                        turn: spin.turn,
                        sway: sway,
                        place: firstMedal + i,
                        onTap: () => onTap(item),
                      );
                    },
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _RailPainter extends CustomPainter {
  _RailPainter(this.c);
  final ShopColours c;

  @override
  void paint(Canvas canvas, Size size) {
    final bar = Rect.fromLTWH(4, 2, size.width - 8, 8);
    final paint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: c.rail,
      ).createShader(bar);
    canvas.drawRRect(RRect.fromRectAndRadius(bar, const Radius.circular(4)), paint);
    for (final x in [6.0, size.width - 6]) {
      canvas.drawCircle(Offset(x, 6), 6, Paint()..color = c.rail.last);
      canvas.drawCircle(Offset(x, 6), 4.5, Paint()..color = c.rail.first);
    }
  }

  @override
  bool shouldRepaint(_RailPainter old) => old.c.rail.first != c.rail.first;
}

class _Medal extends StatelessWidget {
  const _Medal({
    required this.item,
    required this.avatarId,
    required this.entrance,
    required this.turn,
    required this.sway,
    required this.place,
    required this.onTap,
  });

  final ShopItem item;
  final String? avatarId;
  final ({double drop, double swing, double settled}) entrance;
  final double turn;
  final Animation<double>? sway;
  final int place;
  final VoidCallback onTap;

  static const _disc = 82.0;
  static const _ribbon = 20.0;

  @override
  Widget build(BuildContext context) {
    final s = ShopColours.of(context);
    final medal = SizedBox(
      width: _disc,
      height: _disc + _ribbon,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          Positioned.fill(child: CustomPaint(painter: _RibbonPainter(s))),
          _Turned(
            turn: turn,
            child: ShopPreview(item: item, avatarId: avatarId, size: _disc, medal: true),
          ),
        ],
      ),
    );
    return Semantics(
      button: true,
      label: shopItemLabel(item),
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Column(
            children: [
              Opacity(
                opacity: 1 - entrance.drop,
                child: Transform.translate(
                  offset: Offset(0, -50 * entrance.drop),
                  // Its own layer, so the sway repaints nothing around it.
                  child: RepaintBoundary(
                    child: AnimatedBuilder(
                      animation: sway ?? kAlwaysDismissedAnimation,
                      child: RepaintBoundary(child: medal),
                      builder: (_, child) => Transform.rotate(
                        angle: entrance.swing +
                            (sway == null ? 0 : entrance.settled * medalSway(sway!.value, place)),
                        alignment: Alignment.topCenter,
                        child: child,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Text(item.name.replaceAll(' Ring', ''),
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 13, height: 1.15, fontWeight: FontWeight.w700, color: s.ink)),
              const SizedBox(height: 3),
              ShopPrice(item: item),
            ],
          ),
        ),
      ),
    );
  }
}

/// Two crossing straps from the rail down to the disc.
class _RibbonPainter extends CustomPainter {
  _RibbonPainter(this.c);
  final ShopColours c;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width / 2;
    Path strap(double dir) => Path()
      ..moveTo(x + dir * 17, -4)
      ..lineTo(x + dir * 5, -4)
      ..lineTo(x - dir * 7, 30)
      ..lineTo(x + dir * 5, 30)
      ..close();
    canvas.drawPath(strap(1), Paint()..color = c.ribbon.last);
    canvas.drawPath(strap(-1), Paint()..color = c.ribbon.first);
  }

  @override
  bool shouldRepaint(_RibbonPainter old) => old.c.ribbon.first != c.ribbon.first;
}

/// "New picks in X h Y m", moving once a minute while the Shop is on screen
/// ([TickerMode] is off for a hidden tab and behind a pushed page).
class NewPicksCountdown extends StatefulWidget {
  const NewPicksCountdown({super.key, required this.now, required this.onNewDay});

  final DateTime Function() now;
  final VoidCallback onNewDay;

  @override
  State<NewPicksCountdown> createState() => _NewPicksCountdownState();
}

class _NewPicksCountdownState extends State<NewPicksCountdown> {
  Timer? _timer;
  late String _day = localDateString(widget.now());

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _timer?.cancel();
    if (TickerMode.valuesOf(context).enabled) _arm();
  }

  void _arm() {
    final now = widget.now();
    _timer = Timer(Duration(seconds: 61 - now.second), () {
      if (!mounted) return;
      setState(() {});
      _checkDay();
      _arm();
    });
    // After this build: the page it tells may rebuild.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _checkDay();
    });
  }

  void _checkDay() {
    final day = localDateString(widget.now());
    if (day == _day) return;
    _day = day;
    widget.onNewDay();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(
        newPicksText(widget.now()),
        textAlign: TextAlign.center,
        style: TextStyle(
            fontSize: 13, fontWeight: FontWeight.w700, color: ShopColours.of(context).ink),
      );
}
