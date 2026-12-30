import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:gym_buddy_app/services/level_service.dart';

/// The "x/y" denominator the header shows for a level.
int headerLevelWidth(LevelInfo i) => i.xpForNextLevel - i.xpForThisLevel;

/// What the header's semantics say, always from the target numbers.
String headerSemanticLabel(int coins, LevelInfo i) =>
    'Coins $coins, level ${i.level}, ${i.xpIntoCurrentLevel} of ${headerLevelWidth(i)} XP';

enum HeaderStepKind { fill, levelUp, remainder }

/// One beat of the XP motion. [fill] and [remainder] count xp [fromXp] to
/// [toXp] inside a level of [width]; [levelUp] is the pop, with the label
/// jumping to [level] and the bar switching to the new level's [width].
class HeaderStep {
  const HeaderStep(
    this.kind, {
    this.fromXp = 0,
    this.toXp = 0,
    this.width = 0,
    this.level = 0,
  });

  final HeaderStepKind kind;
  final int fromXp;
  final int toXp;
  final int width;
  final int level;

  @override
  bool operator ==(Object other) =>
      other is HeaderStep &&
      other.kind == kind &&
      other.fromXp == fromXp &&
      other.toXp == toXp &&
      other.width == width &&
      other.level == level;

  @override
  int get hashCode => Object.hash(kind, fromXp, toXp, width, level);

  @override
  String toString() =>
      'HeaderStep($kind, $fromXp->$toXp of $width, level $level)';
}

/// Ordered xp steps from [old] to [next]. Empty means nothing to animate
/// (no xp change, or a level that went down): the caller snaps.
/// A credit that crosses several levels is one level-up beat: the old level's
/// width fills to full, the number jumps straight to the new level, and the
/// new level's width fills the remainder.
List<HeaderStep> planHeaderSteps(LevelInfo old, LevelInfo next) {
  if (next.level < old.level) return const [];
  final oldInto = old.xpIntoCurrentLevel;
  final newInto = next.xpIntoCurrentLevel;
  final oldWidth = headerLevelWidth(old);
  if (next.level == old.level) {
    if (newInto == oldInto) return const [];
    return [
      HeaderStep(
        HeaderStepKind.fill,
        fromXp: oldInto,
        toXp: newInto,
        width: oldWidth,
      ),
    ];
  }
  final newWidth = headerLevelWidth(next);
  return [
    HeaderStep(
      HeaderStepKind.fill,
      fromXp: oldInto,
      toXp: oldWidth,
      width: oldWidth,
    ),
    HeaderStep(HeaderStepKind.levelUp, width: newWidth, level: next.level),
    if (newInto > 0)
      HeaderStep(HeaderStepKind.remainder, toXp: newInto, width: newWidth),
  ];
}

/// What the header last displayed (or was heading to) this session. Survives
/// the Dashboard state being disposed and rebuilt by the tab view.
class HeaderRecord {
  const HeaderRecord(this.level, this.coins);
  final LevelInfo level;
  final int coins;
}

/// How a new set of numbers reaches the header.
enum HeaderSyncMode {
  /// Play the count-up.
  animate,

  /// Jump to the numbers and update the record, no motion.
  snap,

  /// Not on an uncovered header yet: show nothing new, try again later.
  hold,
}

/// One decision for every write: background and reduced motion snap; a
/// covered or inactive Dashboard waits; otherwise animate.
HeaderSyncMode headerSyncMode({
  required bool foreground,
  required bool reduceMotion,
  required bool covered,
  required bool tabReady,
}) {
  if (!foreground || reduceMotion) return HeaderSyncMode.snap;
  if (covered || !tabReady) return HeaderSyncMode.hold;
  return HeaderSyncMode.animate;
}

/// Holds the header while an overlay (dialog, sheet, celebration) is up, and
/// for one more [confirm] after it is gone, so the gap between one overlay
/// closing and the next opening (celebration, then streak sheet) does not
/// start the motion behind the next one. A credit with no overlay seen is not
/// delayed. A pushed page ([page]) holds without arming the delay.
class HeaderCoverGate {
  HeaderCoverGate({this.confirm = const Duration(milliseconds: 300)});

  final Duration confirm;
  bool _seen = false;
  DateTime? _clearAt;

  /// True while the header should hold.
  bool covered({
    required bool page,
    required bool overlay,
    required DateTime now,
  }) {
    if (page) return true;
    if (overlay) {
      _seen = true;
      _clearAt = null;
      return true;
    }
    if (!_seen) return false;
    final first = _clearAt;
    if (first == null) {
      _clearAt = now;
      return true;
    }
    if (now.difference(first) < confirm) return true;
    _seen = false;
    _clearAt = null;
    return false;
  }
}

/// Keeps the header on its old numbers while a flow that pays coins is still
/// on screen (finish, check-in, the popups after it). [begin] before the
/// first await of the flow; call the returned closure when the last popup is
/// gone. The closure is safe to call twice. A hold that is never released
/// expires after [expiry], so a hang can never freeze the header.
class HeaderHold extends ChangeNotifier {
  HeaderHold({this.expiry = const Duration(seconds: 20)});

  static final HeaderHold instance = HeaderHold();

  final Duration expiry;
  int _count = 0;

  bool get active => _count > 0;

  VoidCallback begin() {
    var open = true;
    late final Timer timer;
    void release() {
      if (!open) return;
      open = false;
      timer.cancel();
      _count--;
      notifyListeners();
    }

    timer = Timer(expiry, release);
    _count++;
    notifyListeners();
    return release;
  }
}

/// Drives the dashboard header's coin count, XP bar and level-up pop. Owns its
/// controllers and timers; call [dispose]. Widgets listen to it directly.
class HeaderMotion extends ChangeNotifier {
  HeaderMotion(TickerProvider vsync, {this.onSettled})
    : _coin = AnimationController(
        vsync: vsync,
        duration: const Duration(milliseconds: 800),
        value: 1,
      ),
      _bar = AnimationController(
        vsync: vsync,
        duration: const Duration(milliseconds: 700),
        value: 1,
      ),
      _ring = AnimationController(
        vsync: vsync,
        duration: const Duration(milliseconds: 1000),
      ),
      _pop = AnimationController(
        vsync: vsync,
        duration: const Duration(milliseconds: 600),
      ),
      _flip = AnimationController(
        vsync: vsync,
        duration: const Duration(milliseconds: 800),
      ) {
    for (final c in [_coin, _bar, _ring, _pop, _flip]) {
      c.addListener(notifyListeners);
    }
    _coin.addStatusListener(_onDone);
    _bar.addStatusListener(_onDone);
    final rec = session;
    if (rec != null) init(rec.level, rec.coins, sweep: false);
  }

  /// Session-scoped record of the last numbers shown. Cleared with the
  /// entry-sweep lifetime (when the signed-in home screen goes away).
  static HeaderRecord? session;

  void _record() => session = HeaderRecord(target!, coinTarget);

  /// Called once after the last step of an animated credit.
  final VoidCallback? onSettled;

  static const _ease = Curves.easeOutCubic;

  final AnimationController _coin;
  final AnimationController _bar;
  final AnimationController _ring;
  final AnimationController _pop;
  final AnimationController _flip;

  bool ready = false;
  LevelInfo? target;
  int coinTarget = 0;
  int level = 1;
  int width = 1;

  int _coinFrom = 0;
  int _coinTo = 0;
  double _fromXp = 0;
  double _toXp = 0;

  bool _sweepPending = false;
  bool _beat = false;
  LevelInfo? _pending;
  bool _announce = false;
  int _gen = 0;
  bool _disposed = false;
  final Set<Timer> _timers = {};

  int get coins =>
      (_coinFrom + (_coinTo - _coinFrom) * _ease.transform(_coin.value))
          .round();

  double get _xpExact =>
      _fromXp + (_toXp - _fromXp) * _ease.transform(_bar.value);
  int get xp => _xpExact.round();
  double get fraction => (_xpExact / math.max(1, width)).clamp(0.0, 1.0);

  bool get popping => _pop.isAnimating;

  /// 1 to 1.22 in 280 ms, back to 1 in 320 ms.
  double get popScale {
    if (!_pop.isAnimating) return 1;
    const peak = 280 / 600;
    final t = _pop.value;
    return t <= peak
        ? 1 + 0.22 * _ease.transform(t / peak)
        : 1.22 - 0.22 * _ease.transform((t - peak) / (1 - peak));
  }

  /// 0 to 1 in 240 ms, then 1 to 0 in 760 ms.
  double get ringOpacity {
    if (!_ring.isAnimating) return 0;
    final t = _ring.value;
    return t < 0.24
        ? _ease.transform(t / 0.24)
        : 1 - _ease.transform((t - 0.24) / 0.76);
  }

  /// Turns of the header coin's flip, 0 to 1 over 800 ms (eased). 0 at rest.
  double get flipTurns =>
      _flip.isAnimating ? Curves.easeInOutCubic.transform(_flip.value) : 0;

  /// The coin swells to 1.18 at mid-flip and settles back. 1 at rest.
  double get flipScale => _flip.isAnimating
      ? 1 + 0.18 * math.sin(math.pi * flipTurns)
      : 1;

  /// True when [i] and [coins] are what this motion is already showing or
  /// heading to.
  bool matches(LevelInfo i, int coins) {
    final t = target;
    return t != null &&
        coins == coinTarget &&
        t.level == i.level &&
        t.xpIntoCurrentLevel == i.xpIntoCurrentLevel &&
        headerLevelWidth(t) == headerLevelWidth(i);
  }

  /// First real value. Safe to call during build (no notifications). With
  /// [sweep] the bar sits empty, then fills to the value after 600 ms.
  void init(LevelInfo info, int coins, {required bool sweep}) {
    ready = true;
    target = info;
    level = info.level;
    width = headerLevelWidth(info);
    coinTarget = _coinFrom = _coinTo = coins;
    _fromXp = _toXp = sweep ? 0 : info.xpIntoCurrentLevel.toDouble();
    if (sweep) {
      _sweepPending = true;
      _later(600, _startSweep);
    }
    _record();
  }

  /// The one path for every write of coins, level and xp. The first value of
  /// a session sweeps in; a value that differs from the record counts up (or
  /// down) from it; equal values do nothing.
  void sync(LevelInfo level, int newCoins, HeaderSyncMode mode) {
    if (!ready) {
      if (session == null) {
        init(level, newCoins, sweep: mode != HeaderSyncMode.snap);
        return;
      }
      init(session!.level, session!.coins, sweep: false);
    }
    if (matches(level, newCoins)) return;
    switch (mode) {
      case HeaderSyncMode.snap:
        snap(level, newCoins);
      case HeaderSyncMode.animate:
        credit(level, newCoins);
      case HeaderSyncMode.hold:
        break;
    }
  }

  void _startSweep() {
    final t = target;
    if (t == null) return;
    _sweepPending = false;
    level = t.level;
    width = headerLevelWidth(t);
    _animateBar(t.xpIntoCurrentLevel.toDouble(), 1000);
    notifyListeners();
  }

  /// Jump to the numbers with no motion (resume, hidden screen, reduced motion).
  void snap(LevelInfo info, int coins) {
    _gen++;
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
    _beat = false;
    _pending = null;
    _sweepPending = false;
    _announce = false;
    _ring.stop();
    _pop.stop();
    _flip.stop();
    _coin.stop();
    _bar.stop();
    ready = true;
    target = info;
    level = info.level;
    width = headerLevelWidth(info);
    coinTarget = _coinFrom = _coinTo = coins;
    _fromXp = _toXp = info.xpIntoCurrentLevel.toDouble();
    _bar.value = 1;
    _coin.value = 1;
    _record();
    notifyListeners();
  }

  /// The server reported new numbers and the screen is visible.
  void credit(LevelInfo next, int newCoins) {
    if (!ready) return;
    if (newCoins != coinTarget) {
      final up = newCoins > coinTarget;
      _coinFrom = coins; // retarget from the number on screen
      _coinTo = coinTarget = newCoins;
      _announce = true;
      _coin.forward(from: 0);
      if (up) {
        _ring.forward(from: 0);
        _flip.forward(from: 0);
      }
    }
    final old = target!;
    target = next;
    _record();
    if (_sweepPending) return;
    if (_beat) {
      _pending = next;
      return;
    }
    _play(old, next);
  }

  void _play(LevelInfo old, LevelInfo next) {
    final plan = planHeaderSteps(old, next);
    if (plan.isEmpty) {
      if (next.level != level || headerLevelWidth(next) != width) {
        _bar.stop();
        level = next.level;
        width = headerLevelWidth(next);
        _fromXp = _toXp = next.xpIntoCurrentLevel.toDouble();
        _bar.value = 1;
      }
      _settle();
      return;
    }
    _announce = true;
    if (plan.length == 1) {
      width = plan[0].width;
      _animateBar(plan[0].toXp.toDouble(), 700);
      return;
    }
    _levelUp(plan, next);
  }

  Future<void> _levelUp(List<HeaderStep> plan, LevelInfo next) async {
    final gen = _gen;
    _beat = true;
    width = plan[0].width;
    await _animateBar(plan[0].toXp.toDouble(), 600);
    if (_stale(gen)) return;
    // Full: pop, swap the number at the peak, hold 840 ms from this moment.
    _pop.forward(from: 0);
    _later(280, () {
      level = next.level;
      notifyListeners();
    });
    await _wait(840);
    if (_stale(gen)) return;
    width = plan[1].width;
    _bar.stop();
    _fromXp = _toXp = 0;
    _bar.value = 1;
    if (plan.length > 2) {
      await _animateBar(plan[2].toXp.toDouble(), 700);
      if (_stale(gen)) return;
    }
    _beat = false;
    final p = _pending;
    _pending = null;
    if (p != null) {
      _play(next, p);
    } else {
      _settle();
    }
  }

  TickerFuture _animateBar(double toXp, int ms) {
    _fromXp = _xpExact;
    _toXp = toXp;
    _bar.duration = Duration(milliseconds: ms);
    return _bar.forward(from: 0);
  }

  bool _stale(int gen) => _disposed || gen != _gen;

  void _onDone(AnimationStatus s) {
    if (s == AnimationStatus.completed) _settle();
  }

  /// One announcement once every part of an animated credit has landed.
  void _settle() {
    if (!_announce || _disposed || _beat || _sweepPending || _pending != null) {
      return;
    }
    if (_coin.isAnimating || _bar.isAnimating) return;
    _announce = false;
    onSettled?.call();
  }

  void _later(int ms, VoidCallback f) {
    late final Timer t;
    t = Timer(Duration(milliseconds: ms), () {
      _timers.remove(t);
      if (!_disposed) f();
    });
    _timers.add(t);
  }

  Future<void> _wait(int ms) {
    final c = Completer<void>();
    _later(ms, c.complete);
    return c.future;
  }

  @override
  void dispose() {
    _disposed = true;
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
    _coin.dispose();
    _bar.dispose();
    _ring.dispose();
    _pop.dispose();
    _flip.dispose();
    super.dispose();
  }
}

const _tabular = [FontFeature.tabularFigures()];

/// The coin number. Fixed minimum width so the pill does not resize while
/// counting; the ticking digits stay out of semantics.
class HeaderCoinCount extends StatelessWidget {
  const HeaderCoinCount({
    super.key,
    required this.motion,
    required this.style,
    this.fallback,
  });

  final HeaderMotion motion;
  final TextStyle style;

  /// Shown until the motion has its first value; null is unknown, a dash.
  final int? fallback;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 34),
        child: AnimatedBuilder(
          animation: motion,
          builder: (_, __) => Text(
            '${motion.ready ? motion.coins : fallback ?? '–'}',
            style: style.copyWith(fontFeatures: _tabular),
          ),
        ),
      ),
    );
  }
}

/// A 2 px outline just outside its parent (use inside a Positioned.fill with
/// negative insets). Opacity only.
class HeaderCoinRing extends StatelessWidget {
  const HeaderCoinRing({super.key, required this.motion, required this.color});

  final HeaderMotion motion;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: AnimatedBuilder(
        animation: motion,
        builder: (_, __) => Opacity(
          opacity: motion.ringOpacity,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: color, width: 2),
            ),
          ),
        ),
      ),
    );
  }
}

/// Flips [child] once around its vertical axis while [motion] plays a credit.
/// Paint-only, so the layout never moves. Flat (no perspective): the back half
/// shows the child mirrored.
class HeaderCoinFlip extends StatelessWidget {
  const HeaderCoinFlip({super.key, required this.motion, required this.child});

  final HeaderMotion motion;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: motion,
      builder: (_, __) {
        final turns = motion.flipTurns;
        if (turns == 0) return child;
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..rotateY(2 * math.pi * turns)
            ..scaleByDouble(motion.flipScale, motion.flipScale, 1, 1),
          child: child,
        );
      },
    );
  }
}

/// The XP bar and its "LV n · x/y XP ... LV n+1" row, driven by [motion].
class HeaderXpRow extends StatelessWidget {
  const HeaderXpRow({
    super.key,
    required this.motion,
    required this.semanticLabel,
    required this.track,
    required this.fill,
    required this.textColor,
    required this.popColor,
  });

  final HeaderMotion motion;
  final String semanticLabel;
  final Color track;
  final Color fill;
  final Color textColor;
  final Color popColor;

  @override
  Widget build(BuildContext context) {
    final base = TextStyle(
      color: textColor,
      fontSize: 11,
      fontWeight: FontWeight.w600,
      fontFeatures: _tabular,
    );
    return Semantics(
      label: semanticLabel,
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: motion,
        builder: (_, __) {
          final pop = base.copyWith(
            color: motion.popping ? popColor : textColor,
          );
          Widget label(String s) => Transform.scale(
            scale: motion.popScale,
            alignment: Alignment.centerLeft,
            child: Text(s, style: pop),
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(100),
                child: LinearProgressIndicator(
                  value: motion.fraction,
                  minHeight: 6,
                  backgroundColor: track,
                  valueColor: AlwaysStoppedAnimation<Color>(fill),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  // Smaller only where very large text does not fit.
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          label('LV ${motion.level}'),
                          Text(' · ${motion.xp}/${motion.width} XP', style: base),
                          const SizedBox(width: 8), // to the next level
                        ],
                      ),
                    ),
                  ),
                  label('LV ${motion.level + 1}'),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
