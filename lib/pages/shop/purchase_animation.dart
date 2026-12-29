import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import '../../widgets/avatars/animated_coach_max.dart';
import '../../widgets/coin_glyph.dart';
import 'shop_scene.dart';

/// "Coach Max takes over" (owner's mockup, 2026-12-23), in seconds from the
/// tap: the button is pressed, and once the server has taken the coins he
/// leaps on it, knocks the page's words away, eats the coins and cheers.
const kPurchaseDuration = Duration(milliseconds: 5700);

/// The press ends here, and waits here for a slower server.
const kPurchasePress = 0.3;
const kPurchaseCoins = 12;

/// When he hits the ground.
const _landing = 1.5;

const _firstCoin = 2.1, _flight = 0.45, _coinGap = (3.85 - _firstCoin - _flight) / 11;

/// When coin [i] reaches Coach Max.
double _lands(int i) => _firstCoin + i * _coinGap + _flight;

/// Progress of [s] through [from] to [to], 0 to 1.
double _part(double s, double from, double to) => ((s - from) / (to - from)).clamp(0.0, 1.0);

/// Up and back: 0 at both ends, 1 in the middle.
double _pulse(double p) => math.sin(math.pi * p);

/// The page at [s] seconds: how far the button is squashed ([press]), the
/// balance run down ([paid]) in an enlarged chip ([chip]), the preview [hop],
/// the [bubble] popped in (past 1 on its way) and the new button risen
/// ([rise]).
({double press, double paid, double chip, double hop, double bubble, double rise}) purchaseAt(
    double s) {
  final hops = _part(s, 4.3, 5.7);
  return (
    press: s < 0.15
        ? Curves.easeOut.transform(_part(s, 0, 0.15))
        : 1 - 0.5 * _part(s, 0.15, kPurchasePress) + 3 * _part(s, 1.25, 1.4),
    paid: _part(s, 2.5, 3.95),
    chip: _part(s, 2.4, 2.55) * (1 - _part(s, 3.95, 4.1)),
    hop: _pulse(hops * 3 % 1) * (1 - 0.6 * hops),
    bubble: Curves.easeOutBack.transform(_part(s, 4.55, 4.85)),
    rise: Curves.easeOutCubic.transform(_part(s, 5.1, 5.7)),
  );
}

/// Coach Max at [s] seconds: [across] from his place in the row to where he
/// lands, [up] to the top of the leap and then [down] to the ground, [grown]
/// to his full size, stretched [wide] and [tall] about his feet, turned by
/// [tilt], and [jump] off the ground.
({
  double across,
  double up,
  double down,
  double grown,
  double wide,
  double tall,
  double tilt,
  double jump,
  CoachMaxShop face,
}) maxAt(double s) {
  // Every squash as how much of his height is gone.
  var squash = 0.3 * _part(s, kPurchasePress, 0.5) * (1 - _part(s, 0.5, 0.6));
  final leap = _part(s, 0.55, _landing);
  if (leap < 1) squash -= 0.2 * _pulse(leap); // stretched in the air
  final land = _part(s, _landing, 2.1);
  if (leap == 1) squash += 0.34 * (1 - land) * (1 - land) * math.cos(3 * math.pi * land);
  var gulp = false;
  for (var i = 0; i < kPurchaseCoins; i++) {
    squash += 0.07 * _pulse(_part(s, _lands(i), _lands(i) + 0.09));
    gulp |= s > _lands(i) - 0.07 && s < _lands(i) + 0.02;
  }
  squash += 0.18 * _pulse(_part(s, 4.0, 4.3));
  return (
    across: Curves.easeOut.transform(_part(s, 0.55, 1.25)),
    // Low enough to catch the bubble at 0.95.
    up: Curves.easeInOutSine.transform(_part(s, 0.55, 1.1)),
    down: math.pow(_part(s, 1.1, _landing), 1.3).toDouble(),
    grown: Curves.easeInOut.transform(_part(s, 0.55, 1.3)),
    wide: 1 + 0.6 * squash,
    tall: 1 - squash,
    tilt: leap < 1 ? 0.35 * math.sin(2 * math.pi * leap) * (1 - 0.4 * leap) : 0,
    jump: _pulse(_part(s, 4.25, 4.75)),
    face: s < _landing
        ? CoachMaxShop.determined
        : s >= 4.25
            ? CoachMaxShop.cash
            : gulp
                ? CoachMaxShop.gulp
                : CoachMaxShop.keeper,
  );
}

/// What Coach Max knocks off the page: when, how far it flies on a 390 wide
/// screen, how much further it falls, and how many turns it makes.
enum Knock {
  bubble(0.95, 1.7, Offset(330, -420), 160, 0.9),
  name(1.2, 1.9, Offset(-430, -150), 160, -0.7),
  price(1.2, 1.9, Offset(330, -130), 160, 0.9),
  button(1.4, 2.1, Offset(-420, 60), 320, -0.5),
  footnote(1.35, 2.1, Offset(30, 60), 260, 0.25);

  const Knock(this.from, this.to, this.way, this.fall, this.turns);
  final double from, to, fall, turns;
  final Offset way;

  /// How far it is on its way at [s] seconds, 0 to 1.
  double at(double s) => _part(s, from, to);
}

/// [child], knocked off by Coach Max at [s] seconds; in place before, and
/// neither seen, heard nor touched after.
class Knocked extends StatelessWidget {
  const Knocked({super.key, required this.by, required this.s, required this.child});

  final Knock by;
  final double s;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = by.at(s);
    final k = MediaQuery.sizeOf(context).width / 390;
    return IgnorePointer(
      ignoring: p > 0,
      child: Opacity(
        opacity: 1 - Curves.easeIn.transform(p),
        child: Transform.translate(
          offset: by.way * (k * p) + Offset(0, by.fall * k * p * p),
          child: Transform.rotate(angle: by.turns * 2 * math.pi * p, child: child),
        ),
      ),
    );
  }
}

/// Four puffs of dust around [at], where he lands.
class LandingDust extends CustomPainter {
  LandingDust(this.s, this.at, this.color);

  final double s;
  final Offset at;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = _part(s, _landing, 2.05);
    if (p <= 0 || p >= 1) return;
    final out = Curves.easeOut.transform(p);
    final paint = Paint()..color = color.withValues(alpha: 0.55 * (1 - p));
    for (final x in const [-1.0, -0.55, 0.55, 1.0]) {
      canvas.drawCircle(
          at + Offset(x * (52 + 52 * out), -(1.4 - x.abs()) * 24 * out), 7 + 9 * out, paint);
    }
  }

  @override
  bool shouldRepaint(LandingDust old) => old.s != s || old.at != at || old.color != color;
}

/// Where the burst's twelve icons end, from Coach Max's centre on a page at
/// least 390 wide, going round.
@visibleForTesting
const kBurst = [
  Offset(130, 0), Offset(112, 52), Offset(65, 90), //
  Offset(0, 105), Offset(-65, 90), Offset(-112, 52),
  Offset(-130, 0), Offset(-112, -52), Offset(-65, -90),
  Offset(0, -105), Offset(65, -90), Offset(112, -52),
];

/// Every other icon of [kBurst] is a coin; the ones between are stars, cream
/// (0) and green (1) in turn.
int? _burstStar(int i) => i.isEven ? null : i ~/ 2 % 2;

/// Every burst icon at [s] seconds: [reach] of its way out, [scale], [fall]
/// (0 to 1, on its way down and out) and [turn] in radians. They pop to 60 %,
/// settle at the end, stay 0.6 s to be seen, then drop. Null: none.
@visibleForTesting
({double reach, double scale, double fall, double turn})? burstAt(double s) {
  if (s <= 4.3 || s >= 5.5) return null;
  final pop = Curves.easeOut.transform(_part(s, 4.3, 4.45));
  final settle = Curves.easeInOut.transform(_part(s, 4.45, 4.6));
  final fall = Curves.easeIn.transform(_part(s, 5.2, 5.5));
  return (
    reach: 0.6 * pop + 0.4 * settle,
    scale: (1.4 * pop - 0.4 * settle) * (1 - 0.7 * fall),
    fall: fall,
    turn: 2 * math.pi * _part(s, 4.3, 5.5),
  );
}

/// The coins in flight from the balance [from] to Coach Max [to] ([size] big),
/// the [price] dropping under the balance, then the ring, "KA-CHING!" and the
/// burst of coins and stars around him. Fills the page above everything, takes
/// no taps.
class PurchaseOverlay extends StatelessWidget {
  const PurchaseOverlay({
    super.key,
    required this.clock,
    required this.from,
    required this.to,
    required this.size,
    required this.price,
  });

  final Animation<double> clock;
  final GlobalKey from;
  final Offset to;
  final double size;
  final int price;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Positioned.fill(
      child: ExcludeSemantics(
        child: IgnorePointer(
          child: CustomPaint(
            painter: _PurchasePainter(clock, from, to, size, price, context,
                warn: c.warn, shop: ShopColours.of(context), outline: c.flameInk),
          ),
        ),
      ),
    );
  }
}

class _PurchasePainter extends CustomPainter {
  _PurchasePainter(this.clock, this.from, this.to, this.max, this.price, this.context,
      {required this.warn, required this.shop, required this.outline})
      : super(repaint: clock);

  final Animation<double> clock;
  final GlobalKey from;
  final Offset to;
  final double max;
  final int price;
  final BuildContext context;
  final Color warn, outline;
  final ShopColours shop;

  static const _icon = 22.0;
  static final _star = const StarBorder(innerRadiusRatio: 0.48, pointRounding: 0.2)
      .getOuterPath(Rect.fromCircle(center: Offset.zero, radius: _icon / 2));

  /// The balance chip's centre, read each frame.
  Offset? _chip() {
    final box = from.currentContext?.findRenderObject();
    final me = context.findRenderObject();
    if (box is! RenderBox || me is! RenderBox || !box.hasSize) return null;
    return box.localToGlobal(box.size.center(Offset.zero)) -
        me.localToGlobal(Offset.zero);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (clock.value <= 0 || clock.value >= 1) return;
    final s = clock.value * kPurchaseDuration.inMilliseconds / 1000;
    final a = _chip(), b = to;
    if (s < _firstCoin || a == null) return;
    final mouth = b + Offset(0, 0.22 * max);

    final coin = CoinGlyphPainter(warn: warn, small: false);
    for (var i = 0; i < kPurchaseCoins; i++) {
      final p = _part(s, _lands(i) - _flight, _lands(i));
      if (p <= 0 || p >= 1) continue;
      final e = Curves.easeInOut.transform(p);
      // One to the left, the next to the right.
      final bow = (i.isEven ? -1 : 1) * 0.2 * size.width * math.sin(math.pi * e);
      final at = Offset.lerp(a, mouth, e)! + Offset(bow, 0);
      const d = 26.0;
      canvas.save();
      canvas.translate(at.dx, at.dy);
      // Spinning on its edge.
      canvas.scale(math.max(0.12, math.cos(4 * math.pi * p).abs()), 1);
      canvas.translate(-d / 2, -d / 2);
      coin.paint(canvas, const Size.square(d));
      canvas.restore();
    }

    final spent = _part(s, 2.5, 2.8) * (1 - _part(s, 3.95, 4.2));
    if (spent > 0) {
      _text(canvas, '-$price', 18, a + Offset(0, 20 + 16 * Curves.easeOut.transform(_part(s, 2.5, 2.8))),
          shop.ink.withValues(alpha: spent), size);
    }

    _ring(canvas, b, _part(s, 4.3, 5.2));
    final shout = _part(s, 4.3, 4.6);
    if (shout > 0 && s < 5.7) {
      final alpha = 1 - _part(s, 5.35, 5.65);
      _text(
        canvas,
        'KA-CHING!',
        30,
        b + Offset(0.54 * max, -0.42 * max),
        Color.lerp(warn, Colors.white, 0.35)!.withValues(alpha: alpha),
        size,
        outline: outline.withValues(alpha: alpha),
        angle: -0.1,
        scale: Curves.easeOutBack.transform(shout),
      );
    }

    // Last, so above everything.
    final icon = burstAt(s);
    if (icon == null) return;
    final narrow = math.min(1.0, size.width / 390);
    for (var i = 0; i < kBurst.length; i++) {
      final at = b + kBurst[i] * (icon.reach * narrow) + Offset(0, 30 * icon.fall);
      canvas.save();
      canvas.translate(at.dx, at.dy);
      canvas.rotate(icon.turn);
      canvas.scale(icon.scale);
      final star = _burstStar(i);
      if (star != null) {
        canvas.drawPath(
            _star, Paint()..color = shop.stars[star].withValues(alpha: 1 - icon.fall));
      } else {
        // The coin is many strokes, so it fades as one layer.
        final box = Rect.fromCircle(center: Offset.zero, radius: _icon / 2);
        if (icon.fall > 0) {
          canvas.saveLayer(box.inflate(1),
              Paint()..color = Colors.black.withValues(alpha: 1 - icon.fall));
        }
        canvas.translate(box.left, box.top);
        coin.paint(canvas, box.size);
        if (icon.fall > 0) canvas.restore();
      }
      canvas.restore();
    }
  }

  /// The ring at [p], 0 to 1.
  void _ring(Canvas canvas, Offset b, double p) {
    if (p <= 0 || p >= 1) return;
    canvas.save();
    canvas.translate(b.dx, b.dy);
    canvas.scale(0.6 + 1.3 * Curves.easeOut.transform(p));
    canvas.drawCircle(
      Offset.zero,
      82, // 170 across, its 6 px line included
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6
        ..color = shop.gold.withValues(alpha: 1 - p),
    );
    canvas.restore();
  }

  /// [text] centred at [at], or as near as keeps it on the [page].
  void _text(Canvas canvas, String text, double size, Offset at, Color color, Size page,
      {Color? outline, double angle = 0, double scale = 1}) {
    for (final paint in [
      if (outline != null)
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6
          ..strokeJoin = StrokeJoin.round
          ..color = outline,
      Paint()..color = color,
    ]) {
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
              fontFamily: DefaultTextStyle.of(context).style.fontFamily,
              fontSize: size,
              fontWeight: FontWeight.w900,
              foreground: paint),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final half = tp.width / 2 + 8;
      canvas.save();
      canvas.translate(math.min(at.dx, page.width - half), at.dy);
      canvas.rotate(angle);
      canvas.scale(math.max(0.01, scale));
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
      tp.dispose();
    }
  }

  @override
  bool shouldRepaint(_PurchasePainter old) =>
      old.clock != clock || old.to != to || old.price != price || old.warn != warn || old.shop.gold != shop.gold;
}
