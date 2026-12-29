import 'package:flutter/material.dart';

/// From the climb to the ring: the tapped face flies over the closing sheet
/// and lands ([_fly]), then the ring's halves draw in ([ring]) while the number
/// and the nameplate fade in ([words]). At rest all of it is at its end.
class FaceFlight {
  /// The overlay ticks it: Home's own tickers stop when another tab is shown,
  /// and would leave the face hanging in the air.
  FaceFlight(this._overlay) {
    _c.addListener(() {
      if (_c.value * _all >= _air) _land();
    });
  }

  static const _air = 620, _draw = 900, _fade = 300, _all = _air + _draw;

  final OverlayState _overlay;
  late final _c = AnimationController(
      vsync: _overlay, duration: const Duration(milliseconds: _all), value: 1);

  late final _fly = CurvedAnimation(
      parent: _c, curve: const Interval(0, _air / _all, curve: Cubic(.3, .9, .35, 1.08)));
  late final ring = CurvedAnimation(
      parent: _c, curve: const Interval(_air / _all, 1, curve: Cubic(.22, 1, .36, 1)));
  late final words = CurvedAnimation(
      parent: _c, curve: const Interval(_air / _all, (_air + _fade) / _all, curve: Curves.ease));

  /// The streak whose face is in the air.
  final inAir = ValueNotifier<String?>(null);
  OverlayEntry? _entry;

  /// Flies [face], drawn as large as it lands, between two places on the screen.
  void start(String streakId, {required Rect from, required Rect to, required Widget face}) {
    _land();
    final origin = (_overlay.context.findRenderObject()! as RenderBox).localToGlobal(Offset.zero);
    final path = RectTween(begin: from.shift(-origin), end: to.shift(-origin));
    inAir.value = streakId;
    _entry = OverlayEntry(
      // Takes the taps: a swipe now would land the face on somebody else.
      builder: (_) => AbsorbPointer(
        child: ExcludeSemantics(
          child: Stack(children: [
            const SizedBox.expand(),
            AnimatedBuilder(
              animation: _fly,
              builder: (_, child) =>
                  Positioned.fromRect(rect: path.transform(_fly.value)!, child: child!),
              child: FittedBox(
                key: const ValueKey('flying_face'),
                // An emoji avatar is text, and needs a page's text style.
                child: Material(type: MaterialType.transparency, child: face),
              ),
            ),
          ]),
        ),
      ),
    );
    _overlay.insert(_entry!);
    _c.forward(from: 0);
  }

  void _land() {
    _entry
      ?..remove()
      ..dispose();
    _entry = null;
    inAir.value = null;
  }

  void dispose() {
    _land();
    _fly.dispose();
    ring.dispose();
    words.dispose();
    _c.dispose();
    inAir.dispose();
  }
}
