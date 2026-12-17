import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../services/dashboard_refresh.dart';
import '../services/invite_service.dart';
import '../services/team_sync_service.dart';
import '../theme/app_theme.dart';
import 'user_avatar.dart';

typedef InviteCall = Future<InviteAnswer> Function(String code);

/// Home's side of an invite link: at most one page open, and the stored code
/// cleared when it closes (only if it is still that code).
class BuddyInviteOffer {
  BuddyInviteOffer([InviteService? invites]) : _invites = invites ?? InviteService();
  final InviteService _invites;
  bool _busy = false;

  /// Opens [page] for the stored code, if there is one and no page is open.
  /// A link that arrives while the page is open is offered once it closes.
  Future<void> offer(BuildContext context, Widget Function(String code) page) async {
    if (_busy) return;
    _busy = true; // before the first await: a second caller returns above
    String? shown;
    try {
      final code = await _invites.pendingInviteCode();
      if (code != null && context.mounted) {
        shown = code;
        await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page(code)));
      }
    } finally {
      if (shown != null) await _invites.clearPendingCodeIf(shown);
      _busy = false;
    }
    final next = await _invites.pendingInviteCode();
    if (next != null && next != shown && context.mounted) await offer(context, page);
  }
}

enum _Call { preview, join }

/// The full-screen page for an invite link opened by a finished account
/// (approved mockup, six states). The inviter's name and avatar come from the
/// server, never from the link.
class BuddyInvitePage extends StatefulWidget {
  const BuddyInvitePage({
    super.key,
    required this.code,
    this.myAvatarId,
    this.preview,
    this.join,
    this.sync,
    this.onSayHi,
  });

  final String code;
  final String? myAvatarId;

  /// Defaults to InviteService; tests pass fakes.
  final InviteCall? preview;
  final InviteCall? join;

  /// Run after a join, before the tabs are marked stale. Defaults to
  /// TeamSyncService().syncAllTeamsCheckIns.
  final Future<void> Function()? sync;

  /// Say hi on the done state, with the new buddy's id. Null hides it.
  final void Function(String buddyId)? onSayHi;

  @override
  State<BuddyInvitePage> createState() => _BuddyInvitePageState();
}

class _BuddyInvitePageState extends State<BuddyInvitePage> with TickerProviderStateMixin {
  InviteAnswer? _answer; // null while the preview is out
  InviteAnswer? _who; // the last answer that named the inviter
  bool _adding = false;
  _Call _last = _Call.preview;
  bool _still = false; // Remove animations is on

  // Entrance (and the doodles' draw-in), success, and one 60 s clock for the
  // loops: the 2.4 s pulse and the 5 s float both divide it, so it wraps clean.
  late final _enter = AnimationController(vsync: this, duration: const Duration(milliseconds: 3000));
  late final _win = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  late final _clock = AnimationController(vsync: this, duration: const Duration(seconds: 60));

  Animation<double> _at(int startMs, int durMs, [Curve curve = Curves.easeOut]) => CurvedAnimation(
      parent: _enter, curve: Interval(startMs / 3000, (startMs + durMs) / 3000, curve: curve));

  late final _ringDraw = _at(0, 500);
  late final _dotsIn = _at(150, 300);
  late final _pop = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0.8, end: 1.05), weight: 60),
    TweenSequenceItem(tween: Tween(begin: 1.05, end: 1.0), weight: 40),
  ]).animate(_at(100, 350, Curves.linear));
  late final _popFade = _at(100, 200);
  late final _titleIn = _at(300, 300);
  late final _subIn = _at(380, 300);
  late final _primaryIn = _at(520, 300);
  late final _secondaryIn = _at(580, 300);
  late final _safetyIn = _at(700, 300);
  late final _swap = CurvedAnimation(parent: _win, curve: const Interval(0, 0.55, curve: Curves.easeOut));

  @override
  void initState() {
    super.initState();
    _run(_Call.preview);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (_still) {
      _enter.value = 1;
      _clock.stop();
    } else {
      if (_enter.value == 0) _enter.forward();
      if (!_clock.isAnimating) _clock.repeat();
    }
  }

  @override
  void dispose() {
    _enter.dispose();
    _win.dispose();
    _clock.dispose();
    super.dispose();
  }

  Future<void> _run(_Call call) async {
    setState(() {
      _last = call;
      if (call == _Call.join) {
        _adding = true;
      } else {
        _answer = null;
      }
    });
    final svc = InviteService();
    final ask = call == _Call.join ? (widget.join ?? svc.joinInvite) : (widget.preview ?? svc.previewInvite);
    final a = await ask(widget.code);
    if (!mounted) return;
    setState(() {
      _adding = false;
      _answer = a;
      if (a.inviterId != null) _who = a;
    });
    if (a.state == InviteSheetState.alreadyBuddies) _win.value = 1; // both halves, no sparkles
    if (a.state == InviteSheetState.done) {
      if (_still) {
        _win.value = 1;
      } else {
        _win.forward(from: 0);
      }
      try {
        await (widget.sync ?? () => TeamSyncService().syncAllTeamsCheckIns())();
      } catch (_) {
        // The pair is made on the server; the tabs read it again anyway.
      }
      markStale({AppTab.dashboard, AppTab.friends, AppTab.profile});
    }
  }

  String get _name {
    final n = _who?.name;
    return n == null || n.isEmpty ? 'your buddy' : n;
  }

  String get _nameCap => _name[0].toUpperCase() + _name.substring(1);

  void _close() => Navigator.of(context).pop();

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final scheme = Theme.of(context).colorScheme;
    final state = _adding ? InviteSheetState.invite : _answer?.state;
    final swap = _still ? Duration.zero : const Duration(milliseconds: 320);

    final (String title, String sub) = switch (state) {
      null => ('', ''),
      InviteSheetState.invite => ('$_nameCap invited you', 'A streak needs two. Add them as your buddy and start yours.'),
      InviteSheetState.done => ('You and $_name are buddies', 'Your streak starts when you both check in today.'),
      InviteSheetState.alreadyBuddies => ("You're already buddies", '$_nameCap is on your Buddies tab.'),
      InviteSheetState.linkDead => ('This invite link no longer works', 'Ask whoever sent it for a new link.'),
      InviteSheetState.couldNotAdd => ("Couldn't add right now", 'Check your connection and try again in a moment.'),
    };

    final sayHi = widget.onSayHi;
    final buddyId = _who?.inviterId;
    final (Widget primary, Widget? secondary) = switch (state) {
      null => (_PrimaryButton(label: 'Loading', busy: true, still: _still), _SecondaryButton('Not now', _close, _still)),
      InviteSheetState.invite => (
          _PrimaryButton(
              label: _adding ? 'Adding $_name…' : 'Add buddy',
              busy: _adding,
              still: _still,
              onTap: _adding ? null : () => _run(_Call.join)),
          _SecondaryButton('Not now', _adding ? null : _close, _still),
        ),
      InviteSheetState.done => sayHi != null && buddyId != null
          ? (
              _PrimaryButton(label: 'Say hi', still: _still, onTap: () {
                _close();
                sayHi(buddyId);
              }),
              _SecondaryButton('Done', _close, _still),
            )
          : (_PrimaryButton(label: 'Done', still: _still, onTap: _close), null),
      InviteSheetState.alreadyBuddies ||
      InviteSheetState.linkDead =>
        (_PrimaryButton(label: 'OK', still: _still, onTap: _close), null),
      InviteSheetState.couldNotAdd => (
          _PrimaryButton(label: 'Try again', still: _still, onTap: () => _run(_last)),
          _SecondaryButton('Not now', _close, _still),
        ),
    };

    final muted = TextStyle(fontSize: 16, height: 1.4, color: c.subtleText);
    final words = KeyedSubtree(
      key: ValueKey('$state $title'),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        _Rise(_titleIn, 12, Semantics(
          header: true,
          liveRegion: true,
          child: Text(title,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 28, height: 1.15, fontWeight: FontWeight.w900, color: scheme.onSurface)),
        )),
        const SizedBox(height: 12),
        _Rise(_subIn, 12, ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 300),
          child: Text(sub, textAlign: TextAlign.center, style: muted),
        )),
      ]),
    );

    final buttons = KeyedSubtree(
      key: ValueKey(state == null ? 'loading' : state.name),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (state == InviteSheetState.invite)
          FadeTransition(
            opacity: _safetyIn,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text('Only add people you know.', style: TextStyle(fontSize: 12, color: c.subtleText)),
            ),
          ),
        _Rise(_primaryIn, 16, primary),
        if (secondary != null) ...[const SizedBox(height: 8), _Rise(_secondaryIn, 16, secondary)],
      ]),
    );

    return PopScope(
      canPop: !_adding,
      child: Scaffold(
        body: Stack(children: [
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _DoodlePainter(
                    enter: _enter,
                    clock: _clock,
                    inks: [scheme.onSurface, c.subtleText, c.avatarRing],
                  ),
                ),
              ),
            ),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: box.maxHeight),
                  child: IntrinsicHeight(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 96, 24, 16),
                      child: Column(children: [
                        _ring(c, state),
                        const SizedBox(height: 32),
                        _Switch(duration: swap, child: words),
                        const Spacer(),
                        const SizedBox(height: 24),
                        _Switch(duration: swap, child: buttons),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _ring(AppColors c, InviteSheetState? state) {
    final who = state == InviteSheetState.linkDead ? null : _who; // that state names no one
    final waiting = state == null || state == InviteSheetState.invite || state == InviteSheetState.couldNotAdd;
    final label = switch (state) {
      InviteSheetState.done || InviteSheetState.alreadyBuddies => 'You and $_name, both halves of the ring',
      _ when who != null => "$_nameCap's half of the ring is ready, yours is waiting",
      _ => 'Invite ring',
    };
    Widget avatar(String? id, String? name, Color ring) => Container(
          width: 112,
          height: 112,
          decoration: BoxDecoration(
            color: c.claySurface,
            shape: BoxShape.circle,
            border: Border.all(color: ring, width: 4),
          ),
          child: ClipOval(child: UserAvatar(avatarId: id, name: name, size: 104, bare: true, semanticLabel: '')),
        );
    final Widget centre = who != null
        ? avatar(who.avatarId, who.name, c.coral)
        : state == InviteSheetState.linkDead
            ? Icon(Icons.link_off_rounded, size: 48, color: c.subtleText)
            : state == InviteSheetState.couldNotAdd
                ? Icon(Icons.cloud_off_rounded, size: 48, color: c.subtleText)
                : const SizedBox.shrink();
    return Semantics(
      label: label,
      container: true,
      child: ExcludeSemantics(
        child: SizedBox.square(
          dimension: 200,
          child: Stack(alignment: Alignment.center, children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _RingPainter(
                  draw: _ringDraw,
                  dots: _dotsIn,
                  win: _win,
                  clock: _clock,
                  pulse: waiting && !_still,
                  coral: c.coral,
                  emerald: c.avatarRing,
                  gold: c.warn,
                ),
              ),
            ),
            // Yours grows in on the right on success.
            AnimatedBuilder(
              animation: _swap,
              builder: (_, child) => _swap.value == 0
                  ? const SizedBox.shrink()
                  : Opacity(
                      opacity: _swap.value,
                      child: Transform.translate(
                        offset: Offset(36 * _swap.value, 0),
                        child: Transform.scale(scale: 0.55 * _swap.value, child: child),
                      ),
                    ),
              child: avatar(widget.myAvatarId, null, c.avatarRing),
            ),
            // The inviter's: pops in, then slides left and shrinks on success.
            AnimatedBuilder(
              animation: Listenable.merge([_pop, _swap]),
              builder: (_, child) => Opacity(
                opacity: _popFade.value,
                child: Transform.translate(
                  offset: Offset(-36 * _swap.value, 0),
                  child: Transform.scale(scale: _pop.value * (1 - 0.45 * _swap.value), child: child),
                ),
              ),
              child: centre,
            ),
          ]),
        ),
      ),
    );
  }
}

/// Fades in and rises [dy] px as [t] runs.
class _Rise extends StatelessWidget {
  const _Rise(this.t, this.dy, this.child);
  final Animation<double> t;
  final double dy;
  final Widget child;

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: t,
        child: AnimatedBuilder(
          animation: t,
          builder: (_, child) => Transform.translate(offset: Offset(0, dy * (1 - t.value)), child: child),
          child: child,
        ),
      );
}

/// A state change: the old copy fades out, the new one rises in.
class _Switch extends StatelessWidget {
  const _Switch({required this.duration, required this.child});
  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: duration,
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeOut,
        transitionBuilder: (child, t) => _Rise(t, 12, child),
        child: child,
      );
}

/// Scales to .97 while a finger is down (no gesture arena, so the button
/// keeps its own tap and semantics).
class _Press extends StatefulWidget {
  const _Press({required this.enabled, required this.still, required this.child});
  final bool enabled;
  final bool still;
  final Widget child;

  @override
  State<_Press> createState() => _PressState();
}

class _PressState extends State<_Press> {
  bool _down = false;
  void _set(bool v) {
    if (_down != v && widget.enabled && !widget.still) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) => _set(true),
        onPointerUp: (_) => _set(false),
        onPointerCancel: (_) => _set(false),
        child: AnimatedScale(
          scale: _down ? 0.97 : 1,
          duration: const Duration(milliseconds: 100),
          curve: Curves.easeOut,
          child: widget.child,
        ),
      );
}

class _PrimaryButton extends StatelessWidget {
  const _PrimaryButton({required this.label, required this.still, this.onTap, this.busy = false});
  final String label;
  final bool still;
  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final ink = Theme.of(context).scaffoldBackgroundColor; // #0B1F1A on Emerald Ink
    return _Press(
      enabled: onTap != null,
      still: still,
      child: SizedBox(
        width: double.infinity,
        height: 52,
        child: FilledButton(
          onPressed: onTap,
          style: FilledButton.styleFrom(
            backgroundColor: c.streakOrange,
            foregroundColor: ink,
            disabledBackgroundColor: c.subtleText.withValues(alpha: 0.24),
            disabledForegroundColor: c.subtleText,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          child: busy
              ? Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2.4, color: c.subtleText),
                  ),
                  if (label != 'Loading') ...[const SizedBox(width: 12), Flexible(child: Text(label, overflow: TextOverflow.ellipsis))],
                ])
              : Text(label),
        ),
      ),
    );
  }
}

class _SecondaryButton extends StatelessWidget {
  const _SecondaryButton(this.label, this.onTap, this.still);
  final String label;
  final VoidCallback? onTap;
  final bool still;

  @override
  Widget build(BuildContext context) => _Press(
        enabled: onTap != null,
        still: still,
        child: SizedBox(
          width: double.infinity,
          height: 48,
          child: TextButton(
            onPressed: onTap,
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.onSurface,
              textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            child: Text(label),
          ),
        ),
      );
}

// ── The ring ───────────────────────────────────────────────────────────────

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.draw,
    required this.dots,
    required this.win,
    required this.clock,
    required this.pulse,
    required Color coral,
    required this.emerald,
    required Color gold,
  })  : _coral = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 14
          ..strokeCap = StrokeCap.round
          ..color = coral.withValues(alpha: 0.4),
        _solid = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 14
          ..strokeCap = StrokeCap.round
          ..color = emerald,
        _dot = Paint(),
        _gold = Paint()..color = gold,
        super(repaint: Listenable.merge([draw, dots, win, clock]));

  final Animation<double> draw, dots, win, clock;
  final bool pulse;
  final Color emerald;
  final Paint _coral, _solid, _dot, _gold;

  static const _gap = 0.2; // radians left open at top and bottom: the ring never closes
  static const _half = math.pi - 2 * _gap;
  static final _star = Path()
    ..moveTo(0, -1)
    ..quadraticBezierTo(0.15, -0.15, 1, 0)
    ..quadraticBezierTo(0.15, 0.15, 0, 1)
    ..quadraticBezierTo(-0.15, 0.15, -1, 0)
    ..quadraticBezierTo(-0.15, -0.15, 0, -1)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    final o = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 7;
    final rect = Rect.fromCircle(center: o, radius: r);

    // The inviter's half: from the top, round the left.
    canvas.drawArc(rect, -math.pi / 2 - _gap, -_half * draw.value, false, _coral);

    // Yours: dotted while waiting, drawn solid on success.
    final w = Curves.easeOut.transform((win.value / 0.55).clamp(0.0, 1.0));
    final breathe = pulse ? 0.725 + 0.275 * math.cos(2 * math.pi * clock.value * 25) : 1.0; // 1 .. .45, 2.4 s
    final a = dots.value * breathe * (1 - w);
    if (a > 0) {
      _dot.color = emerald.withValues(alpha: a);
      const n = 9;
      for (var i = 0; i < n; i++) {
        final t = -math.pi / 2 + _gap + _half * i / (n - 1);
        canvas.drawCircle(o + Offset(math.cos(t), math.sin(t)) * r, 3.5, _dot);
      }
    }
    if (w > 0) canvas.drawArc(rect, -math.pi / 2 + _gap, _half * w, false, _solid);

    // Four gold sparkles, about 0.8 s.
    for (var i = 0; i < 4; i++) {
      final t = ((win.value - 0.11 - i * 0.05) / 0.7).clamp(0.0, 1.0);
      if (t == 0 || t == 1) continue;
      final s = 7 * math.sin(math.pi * t);
      final ang = -math.pi / 4 + i * math.pi / 2;
      canvas.save();
      canvas.translate(o.dx + math.cos(ang) * (r + 20), o.dy + math.sin(ang) * (r + 20));
      canvas.scale(s);
      canvas.drawPath(_star, _gold);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.pulse != pulse || old.emerald != emerald;
}

// ── Background doodles ─────────────────────────────────────────────────────

enum _Shape { dumbbell, flame, kettlebell, bolt, star, heart, spiral, squiggle, check, plus }

/// shape, centre as a fraction of the screen, size px, tilt deg, ink (0 cream,
/// 1 mint, 2 emerald), alpha, phase. Kept to the edges, away from the text.
const _doodles = <(_Shape, double, double, double, double, int, double, double)>[
  (_Shape.star, 0.10, 0.06, 26, -10, 0, 0.26, 0.0),
  (_Shape.plus, 0.30, 0.05, 18, 0, 2, 0.30, 1.1),
  (_Shape.bolt, 0.88, 0.07, 28, 12, 2, 0.24, 2.3),
  (_Shape.dumbbell, 0.09, 0.22, 34, -8, 1, 0.22, 0.7),
  (_Shape.heart, 0.91, 0.24, 26, 10, 0, 0.20, 3.1),
  (_Shape.flame, 0.08, 0.38, 30, 6, 2, 0.26, 4.2),
  (_Shape.kettlebell, 0.92, 0.40, 30, -6, 1, 0.22, 1.9),
  (_Shape.spiral, 0.07, 0.53, 26, 0, 0, 0.18, 5.0),
  (_Shape.check, 0.93, 0.55, 24, -4, 2, 0.28, 2.8),
  (_Shape.squiggle, 0.10, 0.68, 34, 8, 1, 0.20, 0.4),
  (_Shape.plus, 0.90, 0.68, 18, 0, 0, 0.24, 3.6),
  (_Shape.star, 0.70, 0.04, 20, 14, 1, 0.20, 4.7),
];

class _DoodlePainter extends CustomPainter {
  _DoodlePainter({required this.enter, required this.clock, required List<Color> inks})
      : _inks = [for (final d in _doodles) inks[d.$6].withValues(alpha: d.$7)],
        super(repaint: Listenable.merge([enter, clock]));

  final Animation<double> enter, clock;
  final List<Color> _inks;
  final _pen = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.4
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  static final Map<_Shape, List<Path>> _paths = {for (final s in _Shape.values) s: _build(s)};
  static final Map<_Shape, List<ui.PathMetric>> _metrics = {
    for (final e in _paths.entries) e.key: [for (final p in e.value) ...p.computeMetrics()],
  };

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final sec = enter.value * 3.0; // draw-in: 0.9 s each, starts staggered across 2 s
    final loop = clock.value * 12; // 5 s float laps in the 60 s clock
    for (var i = 0; i < _doodles.length; i++) {
      final d = _doodles[i];
      final drawn = ((sec - i * 2.0 / (_doodles.length - 1)) / 0.9).clamp(0.0, 1.0);
      if (drawn == 0) continue;
      final ph = 2 * math.pi * loop + d.$8;
      _pen.color = _inks[i];
      canvas.save();
      canvas.translate(d.$2 * size.width, d.$3 * size.height + 6 * math.sin(ph));
      canvas.rotate((d.$5 + 4 * math.sin(ph * 1.3)) * math.pi / 180);
      canvas.scale(d.$4 / 64);
      canvas.translate(-32, -32);
      if (drawn == 1) {
        for (final p in _paths[d.$1]!) {
          canvas.drawPath(p, _pen);
        }
      } else {
        // ponytail: extractPath allocates, but only during the 3 s draw-in.
        for (final m in _metrics[d.$1]!) {
          canvas.drawPath(m.extractPath(0, m.length * drawn), _pen);
        }
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_DoodlePainter old) => false; // repaints through [repaint]

  /// Hand-drawn outlines in a 64 x 64 box.
  static List<Path> _build(_Shape s) {
    switch (s) {
      case _Shape.dumbbell:
        return [
          Path()..addRRect(RRect.fromLTRBR(6, 18, 15, 46, const Radius.circular(3))),
          Path()..addRRect(RRect.fromLTRBR(49, 18, 58, 46, const Radius.circular(3))),
          Path()
            ..moveTo(15, 32)
            ..lineTo(49, 32),
        ];
      case _Shape.flame:
        return [
          Path()
            ..moveTo(32, 6)
            ..cubicTo(40, 18, 52, 26, 50, 42)
            ..cubicTo(48, 54, 40, 60, 32, 60)
            ..cubicTo(22, 60, 14, 52, 14, 42)
            ..cubicTo(14, 30, 26, 24, 32, 6),
          Path()
            ..moveTo(32, 34)
            ..cubicTo(38, 42, 40, 48, 32, 54)
            ..cubicTo(26, 50, 26, 42, 32, 34),
        ];
      case _Shape.kettlebell:
        return [
          Path()
            ..moveTo(22, 24)
            ..cubicTo(20, 6, 44, 6, 42, 24),
          Path()..addOval(Rect.fromCircle(center: const Offset(32, 41), radius: 17)),
        ];
      case _Shape.bolt:
        return [
          Path()
            ..moveTo(36, 4)
            ..lineTo(16, 36)
            ..lineTo(30, 36)
            ..lineTo(26, 60)
            ..lineTo(48, 26)
            ..lineTo(34, 26)
            ..close(),
        ];
      case _Shape.star:
        final p = Path();
        for (var i = 0; i < 10; i++) {
          final r = i.isEven ? 28.0 : 12.0;
          final a = -math.pi / 2 + i * math.pi / 5;
          final pt = Offset(32 + r * math.cos(a), 34 + r * math.sin(a));
          i == 0 ? p.moveTo(pt.dx, pt.dy) : p.lineTo(pt.dx, pt.dy);
        }
        return [p..close()];
      case _Shape.heart:
        return [
          Path()
            ..moveTo(32, 56)
            ..cubicTo(8, 40, 4, 22, 18, 14)
            ..cubicTo(26, 10, 32, 18, 32, 22)
            ..cubicTo(32, 18, 38, 10, 46, 14)
            ..cubicTo(60, 22, 56, 40, 32, 56),
        ];
      case _Shape.spiral:
        final p = Path()..moveTo(32, 32);
        for (var i = 1; i <= 60; i++) {
          final a = i * 0.25;
          final r = 1.0 + i * 0.45;
          p.lineTo(32 + r * math.cos(a), 32 + r * math.sin(a));
        }
        return [p];
      case _Shape.squiggle:
        final p = Path()..moveTo(4, 32);
        for (var x = 4.0; x <= 60; x += 2) {
          p.lineTo(x, 32 + 10 * math.sin((x - 4) / 56 * 3 * math.pi));
        }
        return [p];
      case _Shape.check:
        return [
          Path()
            ..moveTo(10, 34)
            ..lineTo(26, 50)
            ..lineTo(54, 16),
        ];
      case _Shape.plus:
        return [
          Path()
            ..moveTo(32, 10)
            ..lineTo(32, 54),
          Path()
            ..moveTo(10, 32)
            ..lineTo(54, 32),
        ];
    }
  }
}
