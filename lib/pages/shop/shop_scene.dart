import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../data/avatar_catalog.dart';
import '../../services/coin_service.dart';
import '../../services/shop_picks.dart';
import '../../theme/app_theme.dart';
import '../../utils/hex_color.dart';
import '../../widgets/user_avatar.dart';

/// Every colour of the Shop's scenery, and the one place to tune the look.
/// Emerald Ink has the approved mockup's own values (owner, 2026-12-22); the
/// other skins mix theirs from their palette.
class ShopColours {
  const ShopColours._({
    required this.ink,
    required this.stripeLight,
    required this.stripeDark,
    required this.floorLight,
    required this.floorDark,
    this.fadeFrom,
    this.headerChip,
    required this.awning,
    required this.cream,
    required this.wood,
    required this.woodEdge,
    required this.gold,
    required this.rail,
    required this.rare,
    required this.rareCard,
    required this.medal,
    required this.ribbon,
    required this.room,
    required this.roomInk,
    required this.stars,
    required this.podiumShadow,
    required this.label,
    required this.bubble,
  });

  factory ShopColours.of(BuildContext context) {
    final t = Theme.of(context);
    final c = AppColors.of(context);
    final page = t.scaffoldBackgroundColor;
    final dark = t.brightness == Brightness.dark;

    if (page == AccentPalette.emeraldInk.background) {
      const light = Color(0xFF1B4C40), deep = Color(0xFF143A30), floor = Color(0xD90B1F1A); // 85 %
      return ShopColours._(
        ink: t.colorScheme.onSurface,
        stripeLight: light,
        stripeDark: deep,
        floorLight: Color.alphaBlend(floor, light),
        floorDark: Color.alphaBlend(floor, deep),
        fadeFrom: 0.55,
        headerChip: const Color(0xFF0B1F1A),
        awning: const Color(0xFFEA580C),
        cream: const Color(0xFFF8E7C9),
        wood: const Color(0xFFB7793D),
        woodEdge: const Color(0xFF7A4A22),
        gold: const Color(0xFFFBBF24),
        rail: const [Color(0xFFE9C46A), Color(0xFF8B5A2B)],
        rare: const Color(0xFFFF6F5E),
        rareCard: const [Color(0xFF3A1F1C), deep],
        medal: light,
        ribbon: const [Color(0xFFEA580C), Color(0xFFF8E7C9)],
        room: const Color(0xFF12352C),
        roomInk: const Color(0xFFF8E7C9),
        stars: const [Color(0xFFF8E7C9), Color(0xFF50C878)],
        podiumShadow: const Color(0xFF06140F),
        label: const Color(0xFFFBBF24),
        bubble: const (
          paper: Color(0xFFF8E7C9),
          edge: Color(0xFFF8E7C9),
          ink: Color(0xFF0B1F1A),
          muted: Color(0xFF215D4E),
        ),
      );
    }
    return ShopColours._(
      ink: t.colorScheme.onSurface,
      // Behind the header: at most the page's own depth on a light skin, and
      // never the clay slab the header's pill and XP track are made of.
      stripeLight: dark ? c.clayBg : c.cardBackground,
      stripeDark: page,
      floorLight: Color.lerp(c.clayBg, Colors.black, dark ? 0.30 : 0)!,
      floorDark: dark ? Color.lerp(page, Colors.black, 0.30)! : c.claySurface,
      awning: c.streakOrange,
      cream: Color.lerp(Colors.white, c.warn, 0.14)!,
      wood: Color.lerp(c.streakOrange, Colors.black, 0.42)!,
      woodEdge: Color.lerp(c.streakOrange, Colors.black, 0.66)!,
      gold: c.warn,
      rail: [Color.lerp(c.warn, Colors.white, 0.45)!, Color.lerp(c.warn, Colors.black, 0.38)!],
      rare: c.coral,
      rareCard: [c.cardBackground, c.cardBackground],
      medal: c.claySurface,
      ribbon: [c.coral, Color.lerp(c.coral, Colors.black, 0.25)!],
      room: c.sectionBackground,
      roomInk: c.info,
      stars: [c.streakOrange, c.successGreen], // cream would be lost on a light page
      podiumShadow: Color.lerp(c.claySurface, Colors.black, dark ? 0.6 : 0.3)!,
      label: c.subtleText,
      bubble: (
        paper: c.cardBackground,
        edge: c.cardBorder,
        ink: t.colorScheme.onSurface,
        muted: c.subtleText,
      ),
    );
  }

  final Color ink;

  /// The two stripes, and what they darken to at the floor, from [fadeFrom]
  /// (a share of the height; null: from just under the header).
  final Color stripeLight, stripeDark, floorLight, floorDark;
  final double? fadeFrom;

  /// The header's discs, coins pill and XP track; null keeps the skin's own.
  final Color? headerChip;
  final Color awning, cream, wood, woodEdge;
  final Color gold;

  /// The shelf rails, top to bottom.
  final List<Color> rail;

  /// The rare card's border and glow, and its background gradient.
  final Color rare;
  final List<Color> rareCard;

  /// Behind the avatar on a medal, and the top of the fitting room's podium.
  final Color medal;

  /// The two straps a medal hangs on: left, right.
  final List<Color> ribbon;

  /// The fitting room's wall, and the icons drawn on it.
  final Color room, roomInk;

  /// The two kinds of star in the ka-ching burst.
  final List<Color> stars;

  /// Under the podium, and the "Trying on" above it.
  final Color podiumShadow, label;

  /// What Coach Max says.
  final ({Color paper, Color edge, Color ink, Color muted}) bubble;

  /// Every wall colour the shelves' text can land on (or lie between).
  List<Color> get walls => [stripeLight, stripeDark, floorLight, floorDark];
}

/// Gives the shared header the Shop's chip colour, for the Shop alone. The XP
/// track is made of the same clay, so it stands out from the stripes too.
class ShopHeaderColours extends StatelessWidget {
  const ShopHeaderColours({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final chip = ShopColours.of(context).headerChip;
    if (chip == null) return child;
    return Theme(
      data: Theme.of(context).copyWith(extensions: [
        AppColors.of(context).copyWith(claySurface: chip, claySurfaceLight: chip),
      ]),
      child: child,
    );
  }
}

/// The wall behind the whole Shop: six wide stripes, darker to the bottom.
class ShopStripes extends StatelessWidget {
  const ShopStripes({super.key});

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(size: Size.infinite, painter: _StripesPainter(ShopColours.of(context))),
        ),
      );
}

class _StripesPainter extends CustomPainter {
  _StripesPainter(this.c);
  final ShopColours c;

  /// The status bar and the header fit above this: no darkening there where
  /// the skin sets no [ShopColours.fadeFrom].
  static const _header = 170.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width / 6;
    final top = c.fadeFrom ?? (_header / size.height).clamp(0.0, 1.0);
    for (var i = 0; i < 6; i++) {
      final stripe = Rect.fromLTWH(i * w, 0, w + 1, size.height);
      canvas.drawRect(
        stripe,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [top, 1],
            colors: i.isEven ? [c.stripeLight, c.floorLight] : [c.stripeDark, c.floorDark],
          ).createShader(stripe),
      );
    }
  }

  @override
  bool shouldRepaint(_StripesPainter old) =>
      old.c.stripeLight != c.stripeLight || old.c.stripeDark != c.stripeDark;
}

/// The wooden rail and the scalloped awning hanging from it.
class ShopAwning extends StatelessWidget {
  const ShopAwning({super.key});

  static const height = 54.0;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(
          child: CustomPaint(
            size: const Size(double.infinity, height),
            painter: _AwningPainter(ShopColours.of(context), AppColors.of(context).shadowSoft24),
          ),
        ),
      );
}

class _AwningPainter extends CustomPainter {
  _AwningPainter(this.c, this.shadow);
  final ShopColours c;
  final Color shadow;

  static const _rail = 12.0;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    const n = 10;
    final w = size.width / n;
    Path flap(int i) => Path()
      ..moveTo(i * w, _rail - 2)
      ..lineTo((i + 1) * w, _rail - 2)
      ..lineTo((i + 1) * w, size.height - w / 2 - 4)
      ..arcToPoint(Offset(i * w, size.height - w / 2 - 4), radius: Radius.circular(w / 2))
      ..close();
    for (var i = 0; i < n; i++) {
      canvas.drawPath(flap(i).shift(const Offset(0, 3)), Paint()..color = shadow);
    }
    for (var i = 0; i < n; i++) {
      canvas.drawPath(flap(i), Paint()..color = i.isEven ? c.awning : c.cream);
    }
    final rail = Rect.fromLTWH(0, 0, size.width, _rail);
    canvas.drawRect(
      rail,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [c.wood, c.woodEdge],
        ).createShader(rail),
    );
    final grain = Paint()
      ..color = c.woodEdge
      ..strokeWidth = 1;
    for (var x = 10.0; x < size.width; x += 70) {
      canvas.drawLine(Offset(x, 4), Offset(x + 34, 4), grain);
    }
  }

  @override
  bool shouldRepaint(_AwningPainter old) =>
      old.c.cream != c.cream || old.c.wood != c.wood || old.shadow != shadow;
}

/// The fitting room's wall: 78 gym icons, thin and faint, from the approved
/// mockup (owner, 2026-12-23). Home has its own doodles.
class FittingRoomWall extends StatelessWidget {
  const FittingRoomWall({super.key});

  @override
  Widget build(BuildContext context) {
    final s = ShopColours.of(context);
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(size: Size.infinite, painter: _WallPainter(s.room, s.roomInk)),
      ),
    );
  }
}

class _WallPainter extends CustomPainter {
  _WallPainter(this.fill, this.ink);
  final Color fill, ink;

  static const _canvas = Size(390, 844);

  /// The mockup's list: per top edge, the icons as `left:IconDegrees`.
  static const _rows = {
    -6: '-10:A-2 62:B-13 134:C3 206:D19 278:E-19 350:F-18',
    62: '26:F12 98:A-16 170:B1 242:C15 314:D-19 386:E10',
    130: '-10:E-9 62:F-20 134:A-17 206:B5 278:C4 350:D-18',
    198: '26:D-7 98:E-17 170:F13 242:A5 314:B-19 386:C14',
    266: '-10:C-15 62:D-8 134:E18 206:F18 278:A15 350:B-19',
    334: '26:B14 98:C15 170:D3 242:E-19 314:F-8 386:A-20',
    402: '-10:A13 62:B-14 134:C-4 206:D4 278:E-13 350:F12',
    470: '26:F-15 98:A14 170:B-3 242:C13 314:D21 386:E-11',
    538: '-10:E-16 62:F15 134:A14 206:B18 278:C-10 350:D1',
    606: '26:D-16 98:E13 170:F-18 242:A14 314:B-19 386:C17',
    674: '-10:C-9 62:D9 134:E21 206:F12 278:A5 350:B-2',
    742: '26:B7 98:C15 170:D7 242:E1 314:F-3 386:A-7',
    810: '-10:A-11 62:B22 134:C-7 206:D-17 278:E14 350:F-3',
  };

  /// Each in a 44 x 44 box.
  static final _icons = {
    'A': Path() // dumbbell
      ..moveTo(8, 14)
      ..relativeLineTo(0, 16)
      ..moveTo(14, 10)
      ..relativeLineTo(0, 24)
      ..moveTo(30, 10)
      ..relativeLineTo(0, 24)
      ..moveTo(36, 14)
      ..relativeLineTo(0, 16)
      ..moveTo(14, 22)
      ..relativeLineTo(16, 0),
    'B': Path() // water drop
      ..moveTo(22, 4)
      ..cubicTo(30, 14, 36, 20, 36, 30)
      ..relativeArcToPoint(const Offset(-28, 0), radius: const Radius.elliptical(14, 13))
      ..relativeCubicTo(0, -8, 8, -12, 14, -26)
      ..close(),
    'C': Path() // bottle
      ..moveTo(17, 4)
      ..relativeLineTo(10, 0)
      ..relativeLineTo(0, 6)
      ..relativeLineTo(5, 7)
      ..relativeLineTo(0, 21)
      ..relativeArcToPoint(const Offset(-3, 3), radius: const Radius.circular(3))
      ..lineTo(15, 41)
      ..relativeArcToPoint(const Offset(-3, -3), radius: const Radius.circular(3))
      ..lineTo(12, 17)
      ..relativeLineTo(5, -7)
      ..close()
      ..moveTo(12, 24)
      ..relativeLineTo(20, 0),
    'D': Path() // star
      ..addPolygon(const [
        Offset(22, 5), Offset(27, 16), Offset(39, 18), Offset(30, 26), Offset(32, 39), //
        Offset(22, 33), Offset(12, 39), Offset(14, 26), Offset(5, 18), Offset(17, 16),
      ], true),
    'E': Path() // bear
      ..addOval(Rect.fromCircle(center: const Offset(12, 12), radius: 6))
      ..addOval(Rect.fromCircle(center: const Offset(32, 12), radius: 6))
      ..addOval(Rect.fromCircle(center: const Offset(22, 24), radius: 15))
      ..addOval(Rect.fromCircle(center: const Offset(22, 29), radius: 5)),
    'F': Path() // trainer
      ..moveTo(6, 32)
      ..relativeLineTo(4, -18)
      ..relativeLineTo(12, 8)
      ..relativeLineTo(4, -12)
      ..relativeCubicTo(4, 8, 10, 14, 14, 16)
      ..relativeLineTo(0, 8)
      ..lineTo(6, 34)
      ..close(),
  };

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    canvas.drawColor(fill, BlendMode.srcOver);
    // Covers any phone without stretching an icon.
    final k = math.max(size.width / _canvas.width, size.height / _canvas.height);
    canvas.translate((size.width - _canvas.width * k) / 2, 0);
    canvas.scale(k);
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = ink.withValues(alpha: 0.13);
    for (final MapEntry(key: top, value: row) in _rows.entries) {
      for (final entry in row.split(' ')) {
        final colon = entry.indexOf(':');
        canvas.save();
        canvas.translate(int.parse(entry.substring(0, colon)) + 22, top + 22);
        canvas.rotate(int.parse(entry.substring(colon + 2)) * math.pi / 180);
        canvas.translate(-22, -22);
        canvas.drawPath(_icons[entry[colon + 1]]!, pen);
        canvas.restore();
      }
    }
  }

  @override
  bool shouldRepaint(_WallPainter old) => old.fill != fill || old.ink != ink;
}

/// An item as a circle, as avatars are drawn everywhere: the avatar itself,
/// or a ring around the avatar the user wears now. As a [medal] it has a gold
/// border [border] wide, or for a ring one in the ring's own colour, around
/// art [art] across.
class ShopPreview extends StatelessWidget {
  const ShopPreview({
    super.key,
    required this.item,
    required this.avatarId,
    required this.size,
    this.medal = false,
    this.border = 4,
    double? art,
  }) : art = art ?? size * 0.82;

  final ShopItem item;
  final String? avatarId;
  final double size;
  final bool medal;
  final double border;
  final double art;

  @override
  Widget build(BuildContext context) {
    final isAvatar = item.category == kShopAvatar;
    if (medal) {
      final s = ShopColours.of(context);
      return Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: s.medal,
          border: Border.all(color: isAvatar ? s.gold : hexToColor(item.colorHex ?? ''), width: border),
          boxShadow: [
            BoxShadow(
                color: AppColors.of(context).shadowSoft24,
                blurRadius: 8,
                offset: const Offset(0, 4)),
          ],
        ),
        child: UserAvatar(
          avatarId: isAvatar ? avatarIdForAsset(item.assetId) : avatarId ?? 'lion',
          size: art,
          bare: true,
          semanticLabel: '',
        ),
      );
    }
    if (isAvatar) {
      return UserAvatar(
          avatarId: avatarIdForAsset(item.assetId), size: size, semanticLabel: '');
    }
    final w = math.max(4.0, size * 0.08);
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(w * 0.5),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: hexToColor(item.colorHex ?? ''), width: w),
      ),
      child: UserAvatar(avatarId: avatarId ?? 'lion', size: size - w * 3, semanticLabel: ''),
    );
  }
}

/// What Coach Max says: above him with the tail pointing down, or [beside]
/// him in a row, smaller, filling the width with the tail pointing at him.
/// Above him it is as wide as its words, or [wide] as its place.
class ShopBubble extends StatelessWidget {
  const ShopBubble({super.key, required this.text, this.beside = false, this.wide = false});

  final String text;
  final bool beside;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final look = ShopColours.of(context).bubble;
    final align = beside ? TextAlign.start : TextAlign.center;
    final card = Container(
      width: wide ? double.infinity : null,
      constraints: BoxConstraints(maxWidth: beside || wide ? double.infinity : 300),
      padding: beside
          ? const EdgeInsets.symmetric(horizontal: 12, vertical: 7)
          : const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: look.paper,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: look.edge),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: beside ? CrossAxisAlignment.stretch : CrossAxisAlignment.center,
        children: [
          Text(text,
              textAlign: align,
              style: TextStyle(
                  fontSize: beside ? 13 : 15,
                  height: beside ? 1.2 : null,
                  fontWeight: FontWeight.w700,
                  color: look.ink)),
          if (!beside) const SizedBox(height: 2),
          Text('Coach Max · AI',
              textAlign: align,
              style: TextStyle(
                  fontSize: beside ? 12 : 11,
                  height: beside ? 1.2 : null,
                  fontWeight: FontWeight.w600,
                  color: look.muted)),
        ],
      ),
    );
    final tail = CustomPaint(size: const Size(18, 9), painter: _TailPainter(look.paper));
    return Semantics(
      liveRegion: true,
      child: beside
          ? Row(children: [RotatedBox(quarterTurns: 1, child: tail), Expanded(child: card)])
          : Column(mainAxisSize: MainAxisSize.min, children: [card, tail]),
    );
  }
}

class _TailPainter extends CustomPainter {
  _TailPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
        Path()
          ..moveTo(0, -1)
          ..lineTo(size.width, -1)
          ..lineTo(size.width / 2, size.height)
          ..close(),
        Paint()..color = color,
      );

  @override
  bool shouldRepaint(_TailPainter old) => old.color != color;
}
