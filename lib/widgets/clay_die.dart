import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

/// A small clay die, drawn in code on a 48x48 viewBox (no assets). Decoration
/// only: the pip count means nothing for which workout is picked.
///
/// Change [rollTrigger] to play the 900 ms roll (restarts if one is running).
/// 420 ms in, the top face swaps to a different random pip count. With
/// disableAnimations on, nothing moves and the pips just swap.
///
/// The die colours are raw on purpose (CLAUDE.md Raw hex rule): they are
/// character art, like the avatars, and do not follow the accent skin.
class ClayDie extends StatefulWidget {
  const ClayDie({
    super.key,
    required this.size,
    this.topPips = 5,
    this.rollTrigger = 0,
    this.rollOnMount = false,
  }) : assert(topPips >= 1 && topPips <= 6);

  final double size;
  final int topPips;
  final int rollTrigger;

  /// Roll once when first shown (for a die that appears as the result of a
  /// roll, like the one in the random-workout card).
  final bool rollOnMount;

  @override
  State<ClayDie> createState() => ClayDieState();
}

// (time, up as a fraction of size, rotation degrees, scale x, scale y)
const _keys = <(double, double, double, double, double)>[
  (0.00, 0.000, 0, 1.00, 1.00),
  (0.22, 0.400, -28, 1.00, 1.00),
  (0.44, 0.050, 22, 1.00, 1.00),
  (0.58, 0.000, 0, 1.14, 0.82),
  (0.72, 0.125, -8, 1.00, 1.00),
  (0.86, 0.000, 0, 1.06, 0.93),
  (1.00, 0.000, 0, 1.00, 1.00),
];

@visibleForTesting
class ClayDieState extends State<ClayDie> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 900))
        ..addListener(_maybeSwap);
  late int _pips = widget.topPips;
  bool _swapped = true;

  /// Pip count on the top face right now.
  int get shownPips => _pips;
  bool get rolling => _c.isAnimating;
  final _rng = math.Random();

  @override
  void initState() {
    super.initState();
    if (widget.rollOnMount) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _play());
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(ClayDie oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rollTrigger != widget.rollTrigger) _play();
  }

  void _play() {
    if (!mounted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      setState(_swap);
      return;
    }
    _swapped = false;
    _c.forward(from: 0);
  }

  void _maybeSwap() {
    if (!_swapped && _c.value >= 420 / 900) {
      _swapped = true;
      setState(_swap);
    }
  }

  void _swap() => _pips = (_pips + _rng.nextInt(5)) % 6 + 1;

  Matrix4 _matrix(double t) {
    var i = 1;
    while (i < _keys.length - 1 && t > _keys[i].$1) {
      i++;
    }
    final a = _keys[i - 1], b = _keys[i];
    final f = Curves.easeInOut.transform(((t - a.$1) / (b.$1 - a.$1)).clamp(0.0, 1.0));
    double l(double x, double y) => x + (y - x) * f;
    return Matrix4.identity()
      ..translateByDouble(0, -l(a.$2, b.$2) * widget.size, 0, 1)
      ..rotateZ(l(a.$3, b.$3) * math.pi / 180)
      ..scaleByDouble(l(a.$4, b.$4), l(a.$5, b.$5), 1, 1);
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, child) => Transform(
            transform: _matrix(_c.value),
            alignment: const Alignment(0, 0.8), // 50% / 90% of the die
            child: child,
          ),
          child: CustomPaint(painter: _DiePainter(_pips)),
        ),
      ),
    );
  }
}

class _DiePainter extends CustomPainter {
  _DiePainter(this.pips);
  final int pips;

  static final _top = Path()
    ..moveTo(24, 4)
    ..lineTo(42, 14)
    ..lineTo(24, 24)
    ..lineTo(6, 14)
    ..close();
  static final _left = Path()
    ..moveTo(6, 14)
    ..lineTo(24, 24)
    ..lineTo(24, 44)
    ..lineTo(6, 34)
    ..close();
  static final _right = Path()
    ..moveTo(24, 24)
    ..lineTo(42, 14)
    ..lineTo(42, 34)
    ..lineTo(24, 44)
    ..close();

  static const _topPips = <int, List<Offset>>{
    1: [Offset(.5, .5)],
    2: [Offset(.28, .28), Offset(.72, .72)],
    3: [Offset(.28, .28), Offset(.5, .5), Offset(.72, .72)],
    4: [Offset(.28, .28), Offset(.72, .28), Offset(.28, .72), Offset(.72, .72)],
    5: [Offset(.28, .28), Offset(.72, .28), Offset(.28, .72), Offset(.72, .72), Offset(.5, .5)],
    6: [Offset(.28, .24), Offset(.72, .24), Offset(.28, .5), Offset(.72, .5), Offset(.28, .76), Offset(.72, .76)],
  };

  static Paint _grad(Offset a, Offset b, int c1, int c2) => Paint()
    ..shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [Color(c1), Color(c2)],
    ).createShader(Rect.fromPoints(a, b));

  void _pips(Canvas canvas, List<double> m, List<Offset> pts, double r) {
    canvas.save();
    // a b c d e f as a 4x4, column-major
    canvas.transform(Float64List.fromList(
        [m[0], m[1], 0, 0, m[2], m[3], 0, 0, 0, 0, 1, 0, m[4], m[5], 0, 1]));
    final paint = Paint()..color = const Color(0xFF08201A);
    for (final p in pts) {
      canvas.drawCircle(p, r, paint);
    }
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 48, size.height / 48);

    canvas.drawOval(
      Rect.fromCenter(center: const Offset(24, 45.5), width: 30, height: 5.2),
      Paint()..color = const Color(0xFF000000).withValues(alpha: 0.22),
    );

    canvas.drawPath(_top, _grad(const Offset(6, 4), const Offset(42, 24), 0xFFFFF6E3, 0xFFF8E7C9));
    canvas.drawPath(_left, _grad(const Offset(6, 14), const Offset(6, 44), 0xFFEBD7B2, 0xFFD9BF92));
    canvas.drawPath(_right, _grad(const Offset(24, 14), const Offset(24, 44), 0xFFD2B98C, 0xFFB99D6E));

    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..strokeJoin = StrokeJoin.round
      ..color = const Color(0xFF8C6F44).withValues(alpha: 0.55);
    for (final p in [_top, _left, _right]) {
      canvas.drawPath(p, edge);
    }

    _pips(canvas, const [18, 10, -18, 10, 24, 4], _topPips[pips]!, 0.10);
    _pips(canvas, const [18, 10, 0, 20, 6, 14], const [Offset(.28, .28), Offset(.72, .72)], 0.095);
    _pips(canvas, const [18, -10, 0, 20, 24, 24],
        const [Offset(.22, .22), Offset(.5, .5), Offset(.78, .78)], 0.09);

    canvas.restore();
  }

  @override
  bool shouldRepaint(_DiePainter old) => old.pips != pips;
}
